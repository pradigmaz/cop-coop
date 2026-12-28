#include "stdafx.h"
#include "game_sv_freemp.h"
#include "Level.h"

#include "alife_simulator.h"
#include "alife_object_registry.h"
#include "alife_graph_registry.h"
#include "alife_time_manager.h"
#include "ai_space.h" // COOP
#include "../../xrScripts/script_engine.h" // COOP: world tick calls a Lua function
#include "../../xrEngine/IGame_Persistent.h" // COOP: weather effect heartbeat

#include "restriction_space.h"
#include "../xrServerEntities/clsid_game.h"
#include "../../xrNetServer/SQLConnect.h"
#include "../Actor.h"
#include "../ActorCondition.h"
#include <actor_mp_client.h>
#include <Inventory.h>
#include <Weapon.h>
#include <WeaponMagazined.h>
#include "../Car.h"

game_sv_freemp::game_sv_freemp()
	:pure_relcase(&game_sv_freemp::net_Relcase)
{
	m_type = eGameIDFreeMP;

#ifdef IXR_MP_SQL
	GSQLConnector = new DBService;
	GSQLConnector->Connect();
	GSQLConnector->Test();

	map_items.clear();
	map_items = GSQLConnector->LoadGame("game_items");
	map_quest.clear();
	map_quest = GSQLConnector->LoadGame("game_quests");
#endif
}

game_sv_freemp::~game_sv_freemp()
{
#ifdef IXR_MP_SQL
	xr_delete(GSQLConnector);
#endif
}

CSE_Abstract* game_sv_freemp::SpawnItemToActor(u16 actorId, LPCSTR name, float condition, u32 ammo_rounds) // COOP (furnpick1): returns the spawned server entity
{
	if (!name) return nullptr;

	if (!pSettings->section_exist(name))
	{
		Msg("! [coop] start kit: section '%s' does not exist, skipped", name);
		return nullptr;
	}

	CSE_Abstract* E = spawn_begin(name);
	E->ID_Parent = actorId;
	E->s_flags.assign(M_SPAWN_OBJECT_LOCAL);	// flags

	CSE_ALifeItemWeapon* pWeapon = smart_cast<CSE_ALifeItemWeapon*>(E);
	if (pWeapon)
	{
		u16 ammo_magsize = pWeapon->get_ammo_magsize();
		pWeapon->a_elapsed = ammo_magsize;
	}

	CSE_ALifeItemPDA* pPda = smart_cast<CSE_ALifeItemPDA*>(E);
	if (pPda)
	{
		pPda->m_original_owner = actorId;
	}

	if (condition >= 0.f)
	{
		CSE_ALifeInventoryItem* pInv = smart_cast<CSE_ALifeInventoryItem*>(E);
		if (pInv) pInv->m_fCondition = condition;
	}

	if (ammo_rounds > 0)
	{
		CSE_ALifeItemAmmo* pAmmo = smart_cast<CSE_ALifeItemAmmo*>(E);
		if (pAmmo) pAmmo->a_elapsed = (u16)ammo_rounds;
	}

	return spawn_end(E, m_server->GetServerClient()->ID);
}

void game_sv_freemp::AddMoneyToPlayer(game_PlayerState* ps, s32 amount)
{
	if (!ps) return;

	Msg("- Add money to player: [%u]%s, %d amount", ps->GameID, ps->getName(), amount);

	s64 total_money = ps->money_for_round;
	total_money += amount;

	if (total_money < 0)
		total_money = 0;

	if (total_money > std::numeric_limits<s32>().max())
	{
		Msg("! The limit of the maximum amount of money has been exceeded.");
		total_money = std::numeric_limits<s32>().max() - 1;
	}

	ps->money_for_round = s32(total_money);
	signal_Syncronize();
}

void game_sv_freemp::OnTransferMoney(NET_Packet& P, ClientID const& clientID)
{
	ClientID to;
	s32 money;

	P.r_clientID(to);
	P.r_s32(money);

	Msg("* Try to transfer money from %u to %u. Amount: %d", clientID.value(), to.value(), money);

	game_PlayerState* ps_from = get_id(clientID);
	if (!ps_from)
	{
		Msg("! Can't find player state with id=%u", clientID.value());
		return;
	}

	game_PlayerState* ps_to = get_id(to);
	if (!ps_to)
	{
		Msg("! Can't find player state with id=%u", to.value());
		return;
	}

	if (money <= 0 || ps_from->money_for_round < money) return;

	AddMoneyToPlayer(ps_from, -money);
	AddMoneyToPlayer(ps_to, money);
}

void game_sv_freemp::on_death(CSE_Abstract* e_dest, CSE_Abstract* e_src)
{
	inherited::on_death(e_dest, e_src);

	if (!ai().get_alife())
		return;

	alife().on_death(e_dest, e_src);
}


// Coop prototype: the single-player spawn data (level.spawn) references NPC profiles and
// A-Life logic that the MP server cannot resolve (e.g. unknown character profile -> fatal error).
// Intentionally empty: only players are spawned, at the respawn points from level.game.
void game_sv_freemp::sls_default()
{
	// Coop prototype: load world objects from the single-player level.spawn.
	// NPCs, stalkers, smart terrains, space restrictors and the SP actor are skipped
	// (they need profiles/A-Life that MP does not have). Object type is decided from the config section only.
	// Note: the round start (game_sv_mp::OnRoundStart) runs SLS_Clear + SLS_Default again, so the world is re-spawned on every call.

	string_path fn_spawn;
	if (!FS.exist(fn_spawn, "$level$", "level.spawn"))
	{
		Msg("! [coop] level.spawn not found, nothing to spawn");
		return;
	}

	extern int g_coop_skip_level_zones; // COOP: console variable coop_skip_level_zones (console_commands.cpp)
	extern int g_coop_alife_switch; // COOP: skipping level.spawn zones is only safe when the A-Life switch manages the registry copies
	auto wanted_class = [](LPCSTR c) -> bool
	{
		static const char* exact[] = { "O_CLMBL", "O_BRKBL", "O_DSTR_S", "O_PHYS_S", "SO_HLAMP", "Z_CFIRE" };
		for (auto e : exact)
			if (0 == xr_strcmp(c, e)) return true;
		return 0 == strncmp(c, "ZS_", 3);
	};

	IReader* SP = FS.r_open(fn_spawn);
	NET_Packet P;
	u32 S_id = 0;
	u32 spawned = 0, skipped = 0;
	std::map<std::string, u32> spawned_stat;
	// COOP: dup1 -- the A-Life registry already holds its own copy of some physic objects (the doors and the bodies of Yanov are in alife.spawn too): a second copy from level.spawn
	// is a duplicate (two doors on one place, in coop only). The key is "section|name"; the objects of A-Life are kept, the copies of level.spawn are skipped.
	std::map<std::string, bool> coop_alife_phys;
	if (ai().get_alife())
	{
		const CALifeObjectRegistry::OBJECT_REGISTRY& coop_reg = ai().alife().objects().objects();
		for (CALifeObjectRegistry::OBJECT_REGISTRY::const_iterator coop_it = coop_reg.begin(); coop_it != coop_reg.end(); ++coop_it)
		{
			CSE_ALifeDynamicObject* coop_o = coop_it->second;
			if (!coop_o) continue;
			LPCSTR coop_nm = coop_o->name_replace();
			if (!coop_nm || !coop_nm[0]) continue;
			coop_alife_phys[std::string(coop_o->name()) + "|" + coop_nm] = true;
		}
	}
	u32 coop_dup_skipped = 0;
	for (IReader* S = SP->open_chunk_iterator(S_id); S; S = SP->open_chunk_iterator(S_id, S))
	{
		P.B.count = S->length();
		S->r(P.B.data, P.B.count);

		u16 ID;
		P.r_begin(ID);
		R_ASSERT(M_SPAWN == ID);

		string64 s_name;
		P.r_stringZ(s_name);

		const bool has_section = pSettings->section_exist(s_name);
		LPCSTR cls = (has_section && pSettings->line_exist(s_name, "class")) ? pSettings->r_string(s_name, "class") : "";
		const bool is_item = has_section && pSettings->line_exist(s_name, "inv_weight");
		if (!coop_alife_phys.empty() && (0 == xr_strcmp(cls, "O_DSTR_S") || 0 == xr_strcmp(cls, "O_PHYS_S")))
		{
			string256 coop_nr;
			P.r_stringZ(coop_nr); // COOP: dup1 -- the name follows the section name in the spawn packet (the packet is rewound below)
			if (coop_alife_phys.find(std::string(s_name) + "|" + coop_nr) != coop_alife_phys.end())
			{
				++coop_dup_skipped;
				++skipped;
				Msg("* [coop-dup1] level.spawn object %s [%s] is already in the A-Life registry: skipped", s_name, coop_nr);
				continue;
			}
		}
		// COOP: with A-Life running the simulator already creates its own copies of the ladders (O_CLMBL) from alife.spawn;
		// two overlapping copies break climbing, so skip the level.spawn ones.
		if (ai().get_alife() && (0 == xr_strcmp(cls, "O_CLMBL") || 0 == xr_strcmp(cls, "O_BRKBL") || 0 == xr_strcmp(cls, "SO_HLAMP") || 0 == xr_strcmp(cls, "Z_CFIRE") || (g_coop_skip_level_zones && g_coop_alife_switch && 0 == strncmp(cls, "ZS_", 3)))) { ++skipped; continue; } // COOP: verified duplicates (counts 896/119/32/22 match A-Life copies)
		if (!(is_item || wanted_class(cls)))
		{
			++skipped;
			continue;
		}

		P.r_begin(ID); // rewind: Process_spawn reads the packet from the start

		ClientID clientID;
		clientID.set(0);
		m_server->m_bSkipGameTypeCheck = true;
		CSE_Abstract* E = m_server->Process_spawn(P, clientID);
		m_server->m_bSkipGameTypeCheck = false;
		if (E) { ++spawned; ++spawned_stat[cls]; } else ++skipped;
	}
	FS.r_close(SP);
	Msg("* [coop-dup1] level.spawn: %u duplicates of A-Life physic objects skipped (A-Life names known: %u)", coop_dup_skipped, (u32)coop_alife_phys.size());
	for (const auto& kv : spawned_stat)
		Msg("* [coop] spawned class %s: %u", kv.first.c_str(), kv.second);
	Msg("* [coop] level.spawn: spawned %u objects, skipped %u", spawned, skipped);
}

extern bool coop_rec_spawn_place(LPCSTR nick, u32 cid, Fvector& P, float& yaw); // COOP: rec4a2
u32 g_coop_world_gen = 0; // COOP: stalepos1 -- number of server starts in this process (a new start = a new world: state kept in function statics must be dropped)
u32 g_coop_world_t0 = 0; // COOP: stalepos1 -- Device.dwTimeGlobal at the last server start (for the log)
int g_coop_join_delay = 1000; /* COOP: seatsave1, was 3000 */ // COOP: rec4a2 -- ms between a respawn and the join logic (record apply / newcomer money). Console: coop_join_delay
extern void coop_rec_world_start(); // COOP: rec4a
extern void coop_time_reanchor_once(const char* who); // COOP: worldfix1
extern void coop_time_forget(); // COOP: worldfix1
void coop_down_latch(); // COOP: down2 (Actor.cpp)
void coop_down_restore_later(LPCSTR nick, u16 body); // COOP: down5
void coop_down_world_reset(); // COOP: down5
bool coop_down_waiting(LPCSTR nick); // COOP: down6

void game_sv_freemp::Create(shared_str& options)
{
	coop_down_latch(); // COOP: down2 -- the knockdown time is taken once per loaded world
	coop_rec_world_start(); // COOP: rec4a -- a new server starts with an empty store (before the base class makes the world: a loaded save fills the store later)
	inherited::Create(options);
	R_ASSERT2(rpoints[0].size(), "rpoints for players not found");

	switch_Phase(GAME_PHASE_PENDING);

	::Random.seed(GetTickCount());
	m_CorpseList.clear();
}

// COOP: spawn point choice. The stock choice is random and does not look at who stands there: two players on one point end up
// inside each other and the physics throws one of them far up. Points with a living player within COOP_RP_CLEAR_RADIUS are skipped
// (if every point is taken, the one farthest from any player is used), and a chosen point is held for a few seconds so two
// spawns in the same moment (the first body may not exist yet) do not pick the same point.
void game_sv_freemp::assign_RP(CSE_Abstract* E, game_PlayerState* ps_who)
{
	CSE_ALifeCreatureActor* coop_pa = smart_cast<CSE_ALifeCreatureActor*>(E);
	if (!coop_pa)
	{
		inherited::assign_RP(E, ps_who); // spectators and everything else: as before
		return;
	}
	// COOP: rec4a2 -- a returning player (an alive LOCKED record is held for him) appears AT THE PLACE of his record: no flash at a spawn point and no teleport seconds later
	if (ps_who)
	{
		struct coop_cid_find
		{
			game_PlayerState* ps;
			u32* cid;
			void operator()(IClient* client)
			{
				xrClientData* cl = static_cast<xrClientData*>(client);
				if (cl && cl->ps == ps)
					*cid = cl->ID.value();
			}
		};
		u32 coop_cid = 0;
		coop_cid_find coop_find{ ps_who, &coop_cid };
		m_server->ForEachClientDo(coop_find);
		Fvector coop_pos;
		float coop_yaw = 0.f;
		if (coop_cid && coop_rec_spawn_place(ps_who->getName(), coop_cid, coop_pos, coop_yaw))
		{
			E->o_Position.set(coop_pos);
			E->o_Angle.set(0.f, coop_yaw, 0.f);
			Msg("* [coop-rec4a2] %s spawns at the place of his record (%.1f %.1f %.1f)", ps_who->getName(), coop_pos.x, coop_pos.y, coop_pos.z);
			return;
		}
	}
	const u32 coop_team = coop_pa->g_team();
	if (coop_team >= TEAM_COUNT || rpoints[coop_team].empty())
	{
		inherited::assign_RP(E, ps_who);
		return;
	}
	constexpr float COOP_RP_CLEAR_RADIUS = 2.0f;
	constexpr u32   COOP_RP_HOLD_MS = 4000;

	xr_vector<RPoint>& coop_rp = rpoints[coop_team];
	xr_vector<float> coop_mind(coop_rp.size(), flt_max);
	u32 coop_players = 0;
	struct coop_rp_scan
	{
		xr_vector<RPoint>* rp;
		xr_vector<float>* mind;
		game_PlayerState* self;
		u32* players;
		void operator()(IClient* client)
		{
			xrClientData* cl = static_cast<xrClientData*>(client);
			game_PlayerState* ps = cl->ps;
			if (!ps || ps == self || ps->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD))
				return;
			CActor* a = smart_cast<CActor*>(Level().Objects.net_Find(ps->GameID));
			if (!a || !a->g_Alive())
				return;
			++(*players);
			for (u32 i = 0; i < rp->size(); ++i)
			{
				const float d = (*rp)[i].P.distance_to(a->Position());
				if (d < (*mind)[i])
					(*mind)[i] = d;
			}
		}
	} coop_scan{ &coop_rp, &coop_mind, ps_who, &coop_players };
	m_server->ForEachClientDo(coop_scan);

	const u32 coop_now = Level().timeServer();
	xr_vector<u32> coop_free;
	for (u32 i = 0; i < coop_rp.size(); ++i)
		if (coop_mind[i] > COOP_RP_CLEAR_RADIUS && coop_rp[i].TimeToUnfreeze <= coop_now)
			coop_free.push_back(i);

	u32 coop_pick = 0;
	if (!coop_free.empty())
		coop_pick = coop_free[::Random.randI((int)coop_free.size())];
	else
		for (u32 i = 1; i < coop_rp.size(); ++i) // every point is taken or held: the one farthest from any living player
			if (coop_mind[i] > coop_mind[coop_pick])
				coop_pick = i;

	coop_rp[coop_pick].TimeToUnfreeze = coop_now + COOP_RP_HOLD_MS;
	E->o_Position.set(coop_rp[coop_pick].P);
	E->o_Angle.set(coop_rp[coop_pick].A);
}

// player connect #1
void game_sv_freemp::OnPlayerConnect(ClientID id_who)
{
	inherited::OnPlayerConnect(id_who);

	xrClientData* xrCData = m_server->ID_to_client(id_who);
	game_PlayerState* ps_who = get_id(id_who);

	if (!xrCData->flags.bReconnect)
	{
		ps_who->clear();
		ps_who->team = 0;
		ps_who->skin = -1;
	};
	ps_who->setFlag(GAME_PLAYER_FLAG_SPECTATOR);

	ps_who->resetFlag(GAME_PLAYER_FLAG_SKIP);

	if (g_dedicated_server && (xrCData == m_server->GetServerClient()))
	{
		ps_who->setFlag(GAME_PLAYER_FLAG_SKIP);
		return;
	}
}

// player connect #2
void game_sv_freemp::OnPlayerConnectFinished(ClientID id_who)
{
	xrClientData* xrCData = m_server->ID_to_client(id_who);
	SpawnPlayer(id_who, "spectator");

	if (xrCData)
	{
		R_ASSERT2(xrCData->ps, "Player state not created yet");
		NET_Packet					P;
		GenerateGameMessage(P);
		P.w_u32(GAME_EVENT_PLAYER_CONNECTED);
		P.w_clientID(id_who);
		xrCData->ps->team = 0;
		xrCData->ps->setFlag(GAME_PLAYER_FLAG_SPECTATOR);
		xrCData->ps->setFlag(GAME_PLAYER_FLAG_READY);
		xrCData->ps->net_Export(P, TRUE);
		u_EventSend(P);
		xrCData->net_Ready = TRUE;
	};
}

void game_sv_freemp::SetSkin(CSE_Abstract* E, u16 Team, u16 ID)
{
	if (!E) return;
	//-------------------------------------------
	CSE_Visual* pV = smart_cast<CSE_Visual*>(E);
	if (!pV) return;
	//-------------------------------------------
	string256 SkinName = {};

	if (pSettings->section_exist("mp_skins_path") && pSettings->line_exist("mp_skins_path", "skin_path"))
	{
		xr_strcpy(SkinName, pSettings->r_string("mp_skins_path", "skin_path"));
	}

	//загружены ли скины для этой комманды
//	if (SkinID != -1) ID = u16(SkinID);

	if (!TeamList.empty() &&
		TeamList.size() > Team &&
		!TeamList[Team].aSkins.empty())
	{
		//загружено ли достаточно скинов для этой комманды
		if (TeamList[Team].aSkins.size() > ID)
		{
			xr_strcat(SkinName, TeamList[Team].aSkins[ID].c_str());
		}
		else
			xr_strcat(SkinName, TeamList[Team].aSkins[0].c_str());
	}
	else
	{
		//скины для такой комманды не загружены
		switch (Team)
		{
		case 0:
			xr_strcat(SkinName, "stalker_hood_multiplayer");
			break;
		case 1:
			xr_strcat(SkinName, "soldat_beret");
			break;
		case 2:
			xr_strcat(SkinName, "stalker_black_mask");
			break;
		default:
			R_ASSERT2(0, "Unknown Team");
			break;
		};
	};

	xr_strcat(SkinName, ".ogf");
	Msg("* Skin - %s", SkinName);
	int len = xr_strlen(SkinName);
	R_ASSERT2(len < 64, "Skin Name is too LONG!!!");
	pV->set_visual(SkinName);
	//-------------------------------------------
}

void game_sv_freemp::OnPlayerReady(ClientID id_who)
{
	switch (Phase())
	{
	case GAME_PHASE_INPROGRESS:
	{
		xrClientData* xrCData = (xrClientData*)m_server->ID_to_client(id_who);
		game_PlayerState* ps = get_id(id_who);
		if (ps->IsSkip())					break;

		if (!(ps->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD)))	break;

		xrClientData* xrSCData = (xrClientData*)m_server->GetServerClient();

		CSE_Abstract* pOwner = xrCData->owner;
		RespawnPlayer(id_who, false);
		pOwner = xrCData->owner;

	} break;

	default:
		break;
	};
}

extern void coop_rec_on_respawn(xrClientData* cl); // COOP: rec4a
extern bool coop_rec_skip_kit(LPCSTR nick); // COOP: rec4a
void game_sv_freemp::RespawnPlayer(ClientID id_who, bool NoSpectator)
{
	inherited::RespawnPlayer(id_who, NoSpectator);

	xrClientData* xrCData = (xrClientData*)m_server->ID_to_client(id_who);
	if (!xrCData) return;

	game_PlayerState* ps = xrCData->ps;
	if (!ps) return;

	CSE_ALifeCreatureActor* pA = smart_cast<CSE_ALifeCreatureActor*>(xrCData->owner);
	if (!pA) return;
	// COOP: rec4a -- the join logic (restore the record / newcomer) runs from coop_rec_tick a few seconds later. The start kit goes to everybody (coop_kit_always 1, the
	// development default) or only to a player with no record (0).
	coop_rec_on_respawn(xrCData);
	if (coop_rec_skip_kit(ps->getName()))
	{
		// COOP: rec4a2 -- items WITHOUT an inventory slot (backpack, PDA, torch) and the knife and the binocular are needed after EVERY spawn; only the rest of the start kit is once-only
		static const char* const coop_system_items[] = { "mp_players_rukzak", "device_pda", "device_torch", "wpn_knife", "wpn_binoc" };
		for (u32 i = 0; i < sizeof(coop_system_items) / sizeof(coop_system_items[0]); ++i)
		{
			if (pSettings->section_exist(coop_system_items[i]))
				SpawnItemToActor(pA->ID, coop_system_items[i]);
			else
				Msg("! [coop-rec4a2] system item '%s': section does not exist, skipped", coop_system_items[i]);
		}
		return;
	}


	string_path fname = {};
	FS.update_path(fname, "$game_config$", "mp\\fmp_respawn_items.ltx");
	CInifile Ini(fname, TRUE);

	if (!Ini.section_exist("spawn"))
	{
		SpawnItemToActor(pA->ID, "mp_players_rukzak");
		SpawnItemToActor(pA->ID, "device_pda");

		return;
	}

	const char* N = nullptr;
	const char* V = nullptr;

	for (u32 k = 0; Ini.r_line("spawn", k, &N, &V); k++)
	{
		u32 Value = 1;
		float cond = -1.f;

		if (V && xr_strlen(V))
		{
			string64 buf;
			Value = atoi(_GetItem(V, 0, buf));
			if (_GetItemCount(V) > 1)
			{
				string64 buf2;
				cond = (float)atof(_GetItem(V, 1, buf2)) / 100.f;
			}
		}

		if (!pSettings->section_exist(N))
		{
			Msg("! [coop] start kit: section '%s' does not exist, skipped", N);
			continue;
		}

		if (pSettings->line_exist(N, "box_size"))
		{
			// ammo: Value = total rounds, split into boxes
			u32 box = pSettings->r_u32(N, "box_size");
			u32 left = Value;
			while (left > 0 && box > 0)
			{
				u32 n = left < box ? left : box;
				SpawnItemToActor(pA->ID, N, -1.f, n);
				left -= n;
			}
			continue;
		}

		for (u32 Iter = 0; Iter < Value; Iter++)
		{
			SpawnItemToActor(pA->ID, N, cond, 0);
		}
	}
}

void game_sv_freemp::OnDetach(u16 eid_who, u16 eid_what)
{
	CSE_ActorMP* e_who = smart_cast<CSE_ActorMP*>(m_server->ID_to_entity(eid_who));
	if (!e_who)
		return;

	CSE_Abstract* e_entity = m_server->ID_to_entity(eid_what);
	if (!e_entity)
		return;

	// drop players bag
	if (!e_who->g_Alive())
	{
		if (e_entity->m_tClassID == CLSID_OBJECT_PLAYERS_BAG)
		{
			OnDetachPlayersBag(e_who, e_entity);
		}
	}
}

// player disconnect
void game_sv_freemp::OnPlayerDisconnect(ClientID id_who, LPSTR Name, u16 GameID)
{
	CActorMP* actor = smart_cast<CActorMP*>(Level().Objects.net_Find(GameID));
	if (!actor) return;

#ifdef IXR_MP_SQL

	if (actor)
	{
		int cur_user_id = GSQLConnector->GetUserIdByName(actor->Name());
		if (cur_user_id > 0)
		{
			GSQLConnector->DeleteInventory(cur_user_id);
			for (PIItem _item : actor->inventory().m_all)
			{
				auto item = _item->cast_game_object();
				if (actor->is_alive()) {

					u64 state = 0;

					if (item->cNameSect() == "device_pda")
						continue;
					if (item->cNameSect() == "bolt")
						continue;
					if (item->cNameSect() == "mp_players_rukzak")
						continue;
					if (item->cNameSect() == "mp_wpn_binoc")
						continue;
					if (item->cNameSect() == "wpn_binoc")
						continue;

					CWeaponMagazined* wpn = smart_cast<CWeaponMagazined*>(item);

					if (wpn != nullptr && wpn->WpnCanShoot())
					{
						DBService::ItemDBState dbState = {};
						dbState.Condition = wpn->GetCondition() * 100;
						dbState.AmmoType = wpn->GetAmmoType();
						dbState.AmmoCount = wpn->GetAmmoElapsed();
						if (wpn->IsScopeAttached() && wpn->get_ScopeStatus() != ALife::eAddonPermanent && wpn->get_ScopeStatus() != ALife::eAddonDisabled)
							dbState.AddonScopeID = map_items[wpn->GetScopeName().c_str()];
						if (wpn->IsSilencerAttached() && wpn->get_SilencerStatus() != ALife::eAddonPermanent && wpn->get_SilencerStatus() != ALife::eAddonDisabled)
							dbState.AddonSilenceID = map_items[wpn->GetSilencerName().c_str()];
						if(wpn->IsGrenadeLauncherAttached() && wpn->get_GrenadeLauncherStatus() != ALife::eAddonPermanent && wpn->get_GrenadeLauncherStatus() != ALife::eAddonDisabled)
							dbState.AddonLauncherID = map_items[wpn->GetGrenadeLauncherName().c_str()];
						state = dbState.dummy;
					}

					GSQLConnector->SaveInventory(cur_user_id, map_items[item->cNameSect().c_str()], state);
				}
			}
			actor->inventory().Clear();
			DBService::UserDBProperty g = 
			{
				cur_user_id,
				actor->conditions().GetHealth(),
				actor->conditions().GetPower(),
				actor->conditions().GetRadiation(),
				actor->conditions().GetPsy(),
				actor->conditions().GetSleepiness(),
				actor->conditions().GetSatiety(),
				actor->conditions().GetThirst(), 
				actor->conditions().BleedingSpeed(), 
				(int)actor->get_money(),
				actor->Community(),
				actor->Position()
			};

			GSQLConnector->UpdateInsertProperty(g);
		}
		else
		{
			Msg("! SOSI DJOPU - %s", actor->Name());
		}
	}
#endif

	if (actor->g_Alive())
	{
		CSE_Abstract* e_entity = server().game->get_entity_from_eid(actor->ID());
		// COOP: a REMOTE player's actor is destroyed the normal way (children first, broadcast to all clients).
// The silent entity_Destroy left a ghost body on the host and orphaned items (assert on host exit).
if (e_entity && id_who != m_server->GetServerClient()->ID)
{
    xrClientData* coop_srv_cl = (xrClientData*)m_server->GetServerClient();
    xr_vector<u16> coop_todo;
    coop_todo.push_back(e_entity->ID);
    for (size_t coop_i = 0; coop_i < coop_todo.size(); ++coop_i)
    {
        CSE_Abstract* coop_e = get_entity_from_eid(coop_todo[coop_i]);
        if (!coop_e) continue;
        for (u32 coop_c = 0; coop_c < coop_e->children.size(); ++coop_c)
            coop_todo.push_back(coop_e->children[coop_c]);
        if (coop_e->owner && coop_e->owner->owner == coop_e && coop_e->owner != coop_srv_cl)
            coop_e->owner->owner = nullptr;
        coop_e->owner = coop_srv_cl;
    }
    NET_Packet coop_P;
    coop_P.w_begin(M_EVENT);
    coop_P.w_u32(Device.dwTimeGlobal - 2 * NET_Latency);
    coop_P.w_u16(GE_DESTROY);
    coop_P.w_u16(e_entity->ID);
    m_server->Process_event_destroy(coop_P, coop_srv_cl->ID, 0, e_entity->ID, nullptr);
}
else
    Level().Server->entity_Destroy(e_entity);
		inherited::OnPlayerDisconnect(id_who, Name, GameID);
	}
        else
        {
                // COOP: player quit while dead - let the normal timer remove the body (before this nothing ran and the corpse stayed forever)
                AllowDeadBodyRemove(id_who, GameID);
        }
}

void game_sv_freemp::OnPlayerKillPlayer(game_PlayerState* ps_killer, game_PlayerState* ps_killed, KILL_TYPE KillType, SPECIAL_KILL_TYPE SpecialKillType, CSE_Abstract* pWeaponA)
{
	if (ps_killed)
	{
		ps_killed->setFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD);
		ps_killed->DeathTime = Device.dwTimeGlobal;
	}
	signal_Syncronize();
}

void game_sv_freemp::OnPlayerRepairItem(NET_Packet& P, ClientID const& clientID)
{
	game_PlayerState* ps = get_id(clientID);
	if (!ps) return;
	u16 itemId = P.r_u16();
	s32 cost = P.r_s32();
	PIItem item = smart_cast<CInventoryItem*>(Level().Objects.net_Find(itemId));
	if (!item) return;
	if (ps->money_for_round < cost) return;
	AddMoneyToPlayer(ps, -cost);
	NET_Packet NP;
	CGameObject::u_EventGen(NP, GE_REPAIR_ITEM, itemId);
	CGameObject::u_EventSend(NP);
	GenerateGameMessage(NP);
	NP.w_u32(GAME_EVENT_MP_REPAIR_SUCCESS);
	NP.w_u16(itemId);
	m_server->SendTo(clientID, NP);
}

// COOP: defined in level_script.cpp (calls coop_net.on_client_message of the host's Lua)
void coop_deliver_client_lua_message(u16 actor_id, LPCSTR msg);

void game_sv_freemp::OnEvent(NET_Packet& P, u16 type, u32 time, ClientID sender)
{
	switch (type)
	{
	case GAME_EVENT_PLAYER_KILL:
	{
		u16 ID = P.r_u16();
		xrClientData* l_pC = (xrClientData*)get_client(ID);
		if (l_pC)
		{
			KillPlayer(l_pC->ID, l_pC->ps->GameID);
		}

		break;
	}
	case GAME_EVENT_TRANSFER_MONEY:
	{
		OnTransferMoney(P, sender);
		break;
	}
	case GAME_EVENT_MP_TRADE:
	{
		OnPlayerTrade(P, sender);
		break;
	}
	case GAME_EVENT_MP_CAR_INPUT:
	{
		u16 CarID = P.r_u16();
		u8 KeyEvent = P.r_u8();
		bool IsHold = !!P.r_u8();

		if (CCar* CarPtr = smart_cast<CCar*>(Level().Objects.net_Find(CarID)))
		{
			if (CarPtr->CoopIsPassengerMe()) // COOP: camfix1 - the key of the remote driver (sent by CCar::OnKeyboardPress of his machine) must not act as a key of the host passenger (camera, gun, fire)
			{
			}
			else if (IsHold)
			{
				CarPtr->OnKeyboardPress(KeyEvent);
			}
			else
			{
				CarPtr->OnKeyboardRelease(KeyEvent);
			}
		}

		break;
	}
	case GAME_EVENT_MP_REPAIR:
	{
		OnPlayerRepairItem(P, sender);
		break;
	}
	case COOP_GAME_EVENT_CAR_DOOR: // COOP: a client uses a door of a car it does not drive; the host operates it
	{
		const u16 coop_car_id = P.r_u16();
		const u16 coop_door_bone = P.r_u16();
		const u8 coop_door_cmd = P.r_elapsed() ? P.r_u8() : u8(0); // COOP: door command (0 use, 1 open, 2 close)
		if (CCar* coop_car = smart_cast<CCar*>(Level().Objects.net_Find(coop_car_id)))
			coop_car->CoopDoorCmd(coop_door_bone, coop_door_cmd);
		break;
	}
	case COOP_GAME_EVENT_COVER: // COOP: a client reports whether it stands in a surge shelter
	{
		const u8 covered = P.r_u8();
		if (xrClientData* coop_cd = (xrClientData*)m_server->ID_to_client(sender))
		{
			if (coop_cd->ps)
			{
				SCoopCover coop_rec;
				coop_rec.covered = covered;
				coop_rec.time = Device.dwTimeGlobal;
				m_coop_cover[coop_cd->ps->GameID] = coop_rec;
			}
		}
		break;
	}
	case COOP_GAME_EVENT_LUAC: // COOP: a text message of a client's Lua
	{
		xr_string coop_msg;
		P.r_stringZ(coop_msg);
		if (xrClientData* coop_cd = (xrClientData*)m_server->ID_to_client(sender))
		{
			if (coop_cd->ps)
				coop_deliver_client_lua_message(coop_cd->ps->GameID, coop_msg.c_str());
		}
		break;
	}
	case GAME_EVENT_MP_ACTOR_SPAWN:
	{
#ifdef IXR_MP_SQL
		game_PlayerState* ps = nullptr;
		if (xrClientData* xrCData = (xrClientData*)m_server->ID_to_client(sender))
		{
			ps = xrCData->ps;
		}

		if (!ps) return;

		CActorMP* actor = smart_cast<CActorMP*>(Level().Objects.net_Find(ps->GameID));
		if (!actor) return;

		GSQLConnector->PushTask
		(
			[actor, ps, this]()
			{
				int cur_user_id = GSQLConnector->GetUserIdByName(ps->getName());

				if (cur_user_id <= 0)
				{
					return;
				}

				DBService::UserDBProperty res_data = GSQLConnector->SelectProperty(cur_user_id);
				if (res_data.health > 0)
				{
					actor->conditions().ChangeHealth(res_data.health);
					actor->conditions().ChangePower(res_data.stamina);
					actor->conditions().ChangeRadiation(res_data.radiation);
					actor->conditions().ChangePsyHealth(res_data.psy);
					actor->conditions().ChangeSleepiness(res_data.sleepiness);
					actor->conditions().ChangeSatiety(res_data.hunger);
					actor->conditions().ChangeThirst(res_data.thirst);
					actor->conditions().ChangeBleeding(res_data.wounds);
					ps->money_for_round = res_data.money;
					ps->team = res_data.community;

					xr_vector<int> items = GSQLConnector->LoadInventory(cur_user_id);
					for (int itm : items)
					{
						auto it = std::find_if(map_items.begin(), map_items.end(), [itm](const auto& pair)
						{
							return pair.second == itm;
						});

						xrCriticalSectionGuard guard(SpawnGuard);
						DoSpawnList[actor->ID()].push_back((*it).first.c_str());
					}
					actor->SetActorPosition(res_data.position);
					signal_Syncronize();
				}
			}
		);
#endif
		break;
	}
	default: inherited::OnEvent(P, type, time, sender);
	}
}

extern void coop_rec_tick(); // COOP: rec3
void game_sv_freemp::Update()
{
	inherited::Update();
	// COOP: npcfix3 -- the shared story also lives in the info registry of the A-Life hero (entity 0), see coop_alife_story_info(); after a load it is copied there once the A-Life is ready
	{
		extern void coop_world_infos_mirror_tick();
		coop_world_infos_mirror_tick();
	}
	if (Phase() == GAME_PHASE_INPROGRESS)
		coop_rec_tick(); // COOP: rec3 -- keeps the records of the players fresh (one player per step)
	// COOP: votel1 -- once a second the Lua side checks the autosave timer and the 5 s countdown of a won vote (coop_saves.autosave_tick). Host only (this is the server loop), the world is running.
	if (Phase() == GAME_PHASE_INPROGRESS)
	{
		static u32 s_coop_autosave_next = 0;
		if (Device.dwTimeGlobal >= s_coop_autosave_next)
		{
			s_coop_autosave_next = Device.dwTimeGlobal + 1000;
			luabind::functor<void> coop_autosave_tick;
			if (ai().script_engine().functor("coop_saves.autosave_tick", coop_autosave_tick))
				coop_autosave_tick();
		}
	}
	// COOP: world tick. The solo hero used to drive the world managers (weather, stash manager, surge...) from the first second of the server. He stays offline
	// now (coop_ghost_online 0), so the host's server loop calls coop_actor.coop_world_tick about 10 times a second, with or without a player actor.
	{
		extern int g_coop_ghost_latched;
		static u32 s_coop_world_next = 0;
		if (!g_coop_ghost_latched && Phase() == GAME_PHASE_INPROGRESS && ai().get_alife() && Device.dwTimeGlobal >= s_coop_world_next)
		{
			s_coop_world_next = Device.dwTimeGlobal + 100;
			luabind::functor<void> coop_world_tick;
			if (ai().script_engine().functor("coop_actor.coop_world_tick", coop_world_tick))
				coop_world_tick();
		}
	}

	if (Phase() != GAME_PHASE_INPROGRESS)
	{
		OnRoundStart();
	}

	xrCriticalSectionGuard guard(SpawnGuard);
	for (auto& [ID, Items] : DoSpawnList)
	{
		for (shared_str ItemName : Items)
		{
			SpawnItemToActor(ID, *ItemName);
		}
	}

	DoSpawnList.clear();
	// COOP: weather heartbeat: re-send the current weather so a player who joined later (or missed a change) catches up
	if (m_coop_weather_name.size() && Device.dwTimeGlobal >= m_coop_weather_next)
	{
		const shared_str coop_w = m_coop_weather_name;
		CoopSyncWeather(coop_w.c_str(), false);
	}
	// COOP: weather effect heartbeat: while the effect runs on the host, tell the clients the remaining time (late joiners, lost message)
	if (m_coop_wfx_name.size() && Device.dwTimeGlobal >= m_coop_wfx_next)
	{
		if (g_pGamePersistent && g_pGamePersistent->Environment().IsWFXPlaying())
			CoopSyncWfx(1, m_coop_wfx_name.c_str(), g_pGamePersistent->Environment().wfx_time);
		else
			m_coop_wfx_name = "";
	}
        // COOP: destroy the empty players bags queued by OnDetachPlayersBag (not inside OnDetach itself)
        if (!m_coop_bags_to_destroy.empty())
        {
                xr_vector<u16> coop_bags;
                coop_bags.swap(m_coop_bags_to_destroy);
                for (u16 coop_bag_id : coop_bags)
                {
                        if (CSE_Abstract* coop_bag = get_entity_from_eid(coop_bag_id))
                                DestroyGameItem(coop_bag);
                }
        }
}

BOOL game_sv_freemp::OnTouch(u16 eid_who, u16 eid_what, BOOL bForced)
{
	CSE_ActorMP* e_who = smart_cast<CSE_ActorMP*>(m_server->ID_to_entity(eid_who));
	if (!e_who)
		return TRUE;

	CSE_Abstract* e_entity = m_server->ID_to_entity(eid_what);
	if (!e_entity)
		return FALSE;

	// pick up players bag
	if (e_entity->m_tClassID == CLSID_OBJECT_PLAYERS_BAG)
	{
		return OnTouchPlayersBag(e_who, e_entity);
	}

	return TRUE;
}

// COOP: with A-Life active, an item created by script (alife():create) inside an online inventory box goes through
// Process_spawn and is NOT put into the A-Life object registry in coop (game_sv_mp has no OnCreate). Scripts then
// cannot find it by alife():object(id) (stash notes/photo cards were duplicated every tick). Register only such
// parented items, like game_sv_Single::OnCreate does for boxes and traders.
void game_sv_freemp::OnCreate(u16 id_who)
{
	if (!ai().get_alife())
		return;

	CSE_Abstract* e_who = get_entity_from_eid(id_who);
	if (!e_who || !e_who->m_bALifeControl || e_who->ID_Parent == 0xffff)
		return;

	CSE_ALifeObject* alife_object = smart_cast<CSE_ALifeObject*>(e_who);
	if (!alife_object)
		return;

	CSE_ALifeDynamicObject* parent = ai().alife().objects().object(alife_object->ID_Parent, true);
	// COOP: hawfix1 -- the same for the items of a TRADER (an A-Life NPC), as game_sv_Single::OnCreate does. The shelf made by buy_supplies (CPurchaseList ->
	// Level().spawn_item) was not registered, so add_offline_impl skipped it (M101) when the trader went offline and the shelf was lost (Hawaiian 42, Savka 608 items).
	// The bodies of the players are not in the A-Life registry (parent == null) and an actor is excluded explicitly: their items are not touched.
	if (!parent)
		return;
	const bool coop_parent_box = smart_cast<CSE_ALifeInventoryBox*>(parent) != nullptr;
	const bool coop_parent_trader = !coop_parent_box && smart_cast<CSE_ALifeTraderAbstract*>(parent) != nullptr && !smart_cast<CSE_ALifeCreatureActor*>(parent);
	if (!coop_parent_box && !coop_parent_trader)
		return;

	// already known to the registry (registered by the A-Life itself)
	if (ai().alife().objects().object(alife_object->ID, true))
		return;

	alife_object->m_bOnline = true;
	alife().create(alife_object);
}

// COOP: name of the weather cycle that owns a keyframe descriptor (the pair of keyframes can come from two different cycles)
static bool coop_find_env_owner(CEnvironment& env, CEnvDescriptor* d, shared_str& owner)
{
	for (auto& kv : env.WeatherCycles)
		for (CEnvDescriptor* x : kv.second)
			if (x == d)
			{
				owner = kv.first;
				return true;
			}
	return false;
}

// COOP: send the host's current weather to all clients (and remember it for the periodic re-send)
void game_sv_freemp::CoopSyncWeather(LPCSTR name, bool forced)
{
	if (!name || !name[0])
		return;
	m_coop_weather_name = name;
	m_coop_weather_next = Device.dwTimeGlobal + 20000;
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_WEATHER);
	P.w_stringZ(name);
	P.w_u8(forced ? 1 : 0);
	// COOP: the exact pair of keyframes the host is blending now (two clients that cross the hour boundary at different moments
	// would otherwise pick different "next" keyframes). Not sent while a weather effect (surge) is playing.
	shared_str coop_w0, coop_w1;
	bool coop_has_pair = false;
	CEnvironment* coop_env = g_pGamePersistent ? &g_pGamePersistent->Environment() : nullptr;
	if (coop_env && !coop_env->bWFX && coop_env->Current[0] && coop_env->Current[1])
		coop_has_pair = coop_find_env_owner(*coop_env, coop_env->Current[0], coop_w0) && coop_find_env_owner(*coop_env, coop_env->Current[1], coop_w1);
	P.w_u8(coop_has_pair ? 1 : 0);
	if (coop_has_pair)
	{
		P.w_stringZ(coop_w0.c_str());
		P.w_stringZ(coop_env->Current[0]->m_identifier.c_str());
		P.w_stringZ(coop_w1.c_str());
		P.w_stringZ(coop_env->Current[1]->m_identifier.c_str());
	}
	u_EventSend(P);
}

// COOP: send a weather effect (surge) of the host to all clients
void game_sv_freemp::CoopSyncWfx(u8 action, LPCSTR name, float time)
{
	if (action == 2)
		m_coop_wfx_name = "";
	else if (name && name[0])
		m_coop_wfx_name = name;
	else
		return;
	m_coop_wfx_next = Device.dwTimeGlobal + 20000;
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_WFX);
	P.w_u8(action);
	P.w_stringZ(name ? name : "");
	P.w_float(time);
	u_EventSend(P);
}

// COOP: send a text message of the host's Lua to every client (they hand it to coop_net.on_message)
void game_sv_freemp::CoopSendLua(LPCSTR msg)
{
	if (!msg || !msg[0])
		return;
	if (xr_strlen(msg) > 7000)
	{
		Msg("! [coop-net] message too long (%u), dropped", (u32)xr_strlen(msg));
		return;
	}
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_LUA);
	P.w_stringZ(msg);
	u_EventSend(P);
}

// COOP: the host forwards a door command to the client that drives the car (every client gets it, only the driver acts)
void game_sv_freemp::CoopSendCarDoor(u16 actorId, u16 carId, u16 bone, u8 cmd)
{
	NET_Packet P;
	GenerateGameMessage(P);
	P.w_u32(COOP_GAME_EVENT_CAR_DOOR_FWD);
	P.w_u16(actorId);
	P.w_u16(carId);
	P.w_u16(bone);
	P.w_u8(cmd);
	u_EventSend(P);
}

// COOP: shelter state of a player as last reported by its client (stale after 4 s -> unknown)
int game_sv_freemp::CoopGetCover(u16 actorId)
{
	auto it = m_coop_cover.find(actorId);
	if (it == m_coop_cover.end())
		return -1;
	if (Device.dwTimeGlobal - it->second.time > 4000)
		return -1;
	return it->second.covered ? 1 : 0;
}

// COOP: single clock for the coop world = A-Life clock (same as game_sv_Single). Without A-Life: the plain MP clock.
static inline bool coop_alife_clock() { return ai().get_alife() && ai().alife().initialized(); }

ALife::_TIME_ID game_sv_freemp::GetStartGameTime()
{
	return coop_alife_clock() ? ai().alife().time_manager().start_game_time() : inherited::GetStartGameTime();
}

ALife::_TIME_ID game_sv_freemp::GetGameTime()
{
	return coop_alife_clock() ? ai().alife().time_manager().game_time() : inherited::GetGameTime();
}

float game_sv_freemp::GetGameTimeFactor()
{
	return coop_alife_clock() ? ai().alife().time_manager().time_factor() : inherited::GetGameTimeFactor();
}

void game_sv_freemp::SetGameTimeFactor(const float fTimeFactor)
{
	if (coop_alife_clock())
		ai().get_alife()->time_manager().set_time_factor(fTimeFactor); // COOP: non-const accessor
	else
		inherited::SetGameTimeFactor(fTimeFactor);
}

ALife::_TIME_ID game_sv_freemp::GetEnvironmentGameTime()
{
	return coop_alife_clock() ? ai().alife().time_manager().game_time() : inherited::GetEnvironmentGameTime();
}

float game_sv_freemp::GetEnvironmentGameTimeFactor()
{
	return coop_alife_clock() ? ai().alife().time_manager().time_factor() : inherited::GetEnvironmentGameTimeFactor();
}

void game_sv_freemp::SetEnvironmentGameTimeFactor(const float fTimeFactor)
{
	if (coop_alife_clock())
		ai().get_alife()->time_manager().set_time_factor(fTimeFactor); // COOP: non-const accessor
	else
		inherited::SetEnvironmentGameTimeFactor(fTimeFactor);
}

// COOP: A-Life online/offline switch (console variable coop_alife_switch 1). Distance used by the switch code (alife_dynamic_object.cpp,
// alife_group_abstract.cpp, alife_online_offline_group.cpp): in single player it is the distance to the solo hero (unchanged);
// in coop it is the distance to the NEAREST LIVING PLAYER (host or any client), so an object stays online while any player is close.
// The player list is rebuilt at most 5 times a second. With no living player the solo hero is used (as before).
extern int   g_coop_alife_switch;
extern float g_coop_alife_distance;
float coop_alife_distance(const Fvector& pos)
{
	CALifeSimulator* sim = ai().get_alife();
	if (!sim)
		return 0.f;
	const Fvector hero_pos = sim->graph().actor()->o_Position;
	if (IsGameTypeSingle() || !g_coop_alife_switch || !g_pGameLevel || !Level().Server)
		return hero_pos.distance_to(pos);

	static xr_vector<Fvector> s_players;
	static u32 s_next = 0;
	static u32 s_gen = 0; // COOP: stalepos1 -- the world (server start) in which s_players was filled
	if (s_gen != g_coop_world_gen) // COOP: stalepos1 -- a NEW server start in this process: the list belongs to the players of the EARLIER world and must not drive the A-Life switch (as in a fresh process: the hero position until a living player is scanned)
	{
		if (!s_players.empty())
			Msg("* [coop-stalepos1] new server start: %u player position(s) of the earlier world dropped (first %.0f %.0f %.0f); the hero at %.0f %.0f %.0f is used until a living player is scanned (%u ms after the server start)",
				(u32)s_players.size(), s_players[0].x, s_players[0].y, s_players[0].z, hero_pos.x, hero_pos.y, hero_pos.z, Device.dwTimeGlobal - g_coop_world_t0);
		s_players.clear();
		s_gen = g_coop_world_gen;
		s_next = 0;
	}
	const u32 now = Device.dwTimeGlobal;
	if (now >= s_next)
	{
		s_next = now + 200;
		xr_vector<Fvector> scanned; // COOP: a scan with nobody alive must NOT replace the last known positions (death/respawn would switch the whole world)
		struct coop_alife_scan
		{
			xr_vector<Fvector>* out;
			void operator()(IClient* client)
			{
				xrClientData* cl = static_cast<xrClientData*>(client);
				CSE_ALifeCreatureActor* a = cl ? smart_cast<CSE_ALifeCreatureActor*>(cl->owner) : nullptr;
				if (a && a->g_Alive())
				{
					// COOP: while a player sits in a car the server-side actor position is stale (the car is exported instead).
					Fvector coop_pos = a->o_Position;
					CObject* coop_obj = Level().Objects.net_Find(a->ID);
					CActor* coop_actor = coop_obj ? smart_cast<CActor*>(coop_obj) : nullptr;
					CHolderCustom* coop_holder = coop_actor ? coop_actor->Holder() : nullptr;
					CCar* coop_car = coop_holder ? coop_holder->cast_car() : nullptr;
					if (coop_car)
						coop_pos = coop_car->Position();
					out->push_back(coop_pos);
				}
			}
		} coop_scan{ &scanned };
		Level().Server->ForEachClientDo(coop_scan);
		if (!scanned.empty())
			s_players.swap(scanned);
		// online radius = coop_alife_distance; the engine keeps its own factor (online = switch * (1 - factor))
		const float ratio = sim->online_distance() / sim->switch_distance();
		if (ratio > 0.1f)
		{
			const float want = g_coop_alife_distance / ratio;
			if (_abs(sim->switch_distance() - want) > 0.5f)
				sim->set_switch_distance(want);
		}
	}
	float best = flt_max;
	for (u32 i = 0; i < s_players.size(); ++i)
		best = _min(best, s_players[i].distance_to(pos));
	return s_players.empty() ? hero_pos.distance_to(pos) : best;
}

// COOP: with coop_alife_switch 1 the actor of a player is never switched offline by the A-Life (alife_dynamic_object.cpp try_switch_offline)
bool coop_alife_keep_online(const CSE_ALifeDynamicObject* obj)
{
	return g_coop_alife_switch && !IsGameTypeSingle() && smart_cast<const CSE_ALifeCreatureActor*>(obj) != nullptr;
}

// COOP: the solo hero (section "actor") is the only CSE_ALifeCreatureActor in the A-Life registry (players are not registered there). In coop he must not go online:
// as a CActor he would have a body at the south spawn, a third map mark and the solo binder. Offline he stays in the registry, so alife():actor() stays valid.
// coop_ghost_online 1 (latched when the server is created, game_sv_mp.cpp) restores the old behaviour.
extern int g_coop_ghost_latched;
bool coop_alife_ghost_blocked(const CSE_ALifeDynamicObject* obj)
{
	if (IsGameTypeSingle() || g_coop_ghost_latched)
		return false;
	const CSE_ALifeCreatureActor* a = smart_cast<const CSE_ALifeCreatureActor*>(obj);
	if (!a || 0 != xr_strcmp(*a->s_name, "actor"))
		return false;
	static bool s_logged = false;
	if (!s_logged) { s_logged = true; Msg("[coop] solo hero (id %d) is kept offline (coop_ghost_online 0)", (int)a->ID); }
	return true;
}

// COOP: rec1 -- PLAYER RECORD. One connected player (body, money, position, every inventory item as its own server spawn record) as a byte string.
// It is meant to travel inside the save file (*.scop_data) next to the world save, one record per player nick (design: PENDING 18-20).
// Layout v1 (little endian): u32 magic "CPR1", u16 version, u16 flags, stringZ nick, s32 money, 3 x float position, float yaw, 8 x float body
// (health power radiation psy sleepiness satiety thirst bleeding), u8 active slot, u16 item count, items, u32 FNV-1a hash of everything before it.
// Item: u8 item flags (1 = weapon), u8 place (0 undefined, 1 slot, 2 belt, 3 backpack, 255 unknown), u8 slot, u16 source id, u16 blob size, blob (Spawn_Write of the
// server entity, client_data inside it carries the exact place), for a weapon also u16 magazine and u16 chamber rounds (the spawn record has no chamber, see rt2).
// COOP: nest1 -- layout v2 = v1 plus, right after the source id of every item, u16 parent = source id of the item that HOLDS it (0xffff = carried by the player
// directly). The items inside an item follow it (depth-first). Records of v1 are still read (all parents = 0xffff).
extern void coop_alife_story_info(LPCSTR info, bool add); // COOP: npcfix2 (alife_simulator_script.cpp): the shared story is also the info registry of the A-Life hero

namespace coop_prec
{
    static const u32 MAGIC = 0x31525043; // "CPR1"
    static const u16 VERSION = 3; // COOP: seatsave1 -- v3 adds the car and the seat of a seated player (v1 and v2 records are still read)
    static const u16 NO_PARENT = 0xffff; // COOP: nest1
    static const u16 F_ALIVE = 1, F_BODY = 2, F_DEAD_NO_ITEMS = 4, F_NESTED_SKIPPED = 8 /* v1 only */, F_HAS_NESTED = 16 /* COOP: nest1, informational */;
    static const u8 IF_WEAPON = 1;

    struct wr
    {
        xr_vector<u8>& v;
        explicit wr(xr_vector<u8>& vec) : v(vec) {}
        void raw(const void* p, size_t n) { const u8* b = static_cast<const u8*>(p); v.insert(v.end(), b, b + n); }
        void put8(u8 x) { raw(&x, 1); }
        void put16(u16 x) { raw(&x, 2); }
        void put32(u32 x) { raw(&x, 4); }
        void puts32(s32 x) { raw(&x, 4); }
        void putf(float x) { raw(&x, 4); }
        void putstr(const char* s) { raw(s, xr_strlen(s) + 1); }
    };

    struct rd
    {
        const u8* p;
        size_t n;
        size_t pos;
        bool bad;
        rd(const u8* ptr, size_t size) : p(ptr), n(size), pos(0), bad(false) {}
        bool raw(void* dst, size_t cnt)
        {
            if (bad || cnt > n - pos) { bad = true; return false; }
            memcpy(dst, p + pos, cnt);
            pos += cnt;
            return true;
        }
        const u8* take(size_t cnt)
        {
            if (bad || cnt > n - pos) { bad = true; return nullptr; }
            const u8* r = p + pos;
            pos += cnt;
            return r;
        }
        u8 get8() { u8 x = 0; raw(&x, 1); return x; }
        u16 get16() { u16 x = 0; raw(&x, 2); return x; }
        u32 get32() { u32 x = 0; raw(&x, 4); return x; }
        s32 gets32() { s32 x = 0; raw(&x, 4); return x; }
        float getf() { float x = 0.f; raw(&x, 4); return x; }
        bool getstr(char* out, size_t cap)
        {
            size_t i = 0;
            while (!bad)
            {
                if (pos >= n || i + 1 >= cap) { bad = true; break; }
                const char c = (char)p[pos++];
                out[i++] = c;
                if (!c) return true;
            }
            out[0] = 0;
            return false;
        }
    };

    static u32 fnv1a(const u8* d, size_t n)
    {
        u32 h = 2166136261u;
        for (size_t i = 0; i < n; ++i) { h ^= d[i]; h *= 16777619u; }
        return h;
    }

    struct stats { u32 items, weapons, nested, no_object, bad, bytes; };

    // COOP: nest1 -- one step of the depth-first walk over the items of a player
    struct walk_ent
    {
        u16 id, parent;
        u32 depth;
        walk_ent(u16 i, u16 p, u32 d) : id(i), parent(p), depth(d) {}
    };

    // COOP: nest1 -- tells (once per distinct text) which item of a player holds which items: it shows what the "owner" items of the game are
    static void log_owner(const char* nick, CSE_Abstract* e)
    {
        static xr_vector<xr_string> seen;
        string512 line;
        xr_sprintf(line, "%s: item %s holds:", nick, e->s_name.c_str());
        for (u32 k = 0; k < e->children.size() && k < 8; ++k)
        {
            CSE_Abstract* c = Level().Server->ID_to_entity(e->children[k]);
            xr_strcat(line, " ");
            xr_strcat(line, c ? c->s_name.c_str() : "?");
        }
        if (e->children.size() > 8)
            xr_strcat(line, " ...");
        for (size_t i = 0; i < seen.size(); ++i)
            if (seen[i] == line)
                return;
        if (seen.size() > 200)
            seen.clear();
        seen.push_back(xr_string(line));
        Msg("* [coop-nest1] %s (%u inside)", line, (u32)e->children.size());
    }
    // refresh = true: client_data of every item := net_Save of its game object, the same thing CLevel::ClientSave does before a world save
    static bool build(xrClientData* cl, xr_vector<u8>& out, stats& st, bool refresh)
    {
        out.clear();
        st.items = st.weapons = st.nested = st.no_object = st.bad = st.bytes = 0;
        if (!cl || !cl->ps || !cl->owner || !Level().Server)
            return false;
        IClient* sc = Level().Server->GetServerClient();
        if (refresh && !sc)
            return false;
        CSE_Abstract* own = cl->owner;
        game_PlayerState* ps = cl->ps;
        CSE_ALifeCreatureActor* act = smart_cast<CSE_ALifeCreatureActor*>(own);
        const bool alive = act && act->g_Alive();
        CObject* ao = Level().Objects.net_Find(own->ID);
        CActor* a = ao ? smart_cast<CActor*>(ao) : nullptr;

        u16 flags = 0;
        if (alive) flags |= F_ALIVE;
        if (a) flags |= F_BODY;
        if (!alive) flags |= F_DEAD_NO_ITEMS;

        wr w(out);
        w.put32(MAGIC);
        w.put16(VERSION);
        const size_t flags_pos = out.size();
        w.put16(flags);
        w.putstr(ps->getName());
        w.puts32((s32)ps->money_for_round);
        // COOP: seatsave1 -- a seated player is written BESIDE the car, not inside it
        CCar* coop_car = (alive && a && a->Holder()) ? a->Holder()->cast_car() : nullptr;
        const Fvector pos = coop_car ? coop_car->CoopExitPoint(a) : (a ? a->Position() : own->o_Position);
        w.putf(pos.x); w.putf(pos.y); w.putf(pos.z);
        w.putf(a ? a->XFORM().k.getH() : own->o_Angle.y);
        if (a)
        {
            CActorCondition& c = a->conditions();
            w.putf(c.GetHealth()); w.putf(c.GetPower()); w.putf(c.GetRadiation()); w.putf(c.GetPsy());
            w.putf(c.GetSleepiness()); w.putf(c.GetSatiety()); w.putf(c.GetThirst()); w.putf(c.BleedingSpeed());
        }
        else
        {
            for (int i = 0; i < 8; ++i) w.putf(0.f);
        }
        w.put8(a ? (u8)a->inventory().GetActiveSlot() : 0xff);
        w.put8(coop_car ? 1 : 0); // COOP: seatsave1 (v3)
        if (coop_car)
        {
            w.put16(coop_car->ID());
            w.put8(a->CoopSeat());
            w.putstr(coop_car->cNameSect().c_str());
            const Fvector cp = coop_car->Position();
            w.putf(cp.x); w.putf(cp.y); w.putf(cp.z);
        }
        const size_t count_pos = out.size();
        w.put16(0);

        u16 count = 0;
        // COOP: nest1 -- depth-first walk: an item is written first, the items inside it follow it, every item carries the source id of its holder
        xr_vector<walk_ent> todo;
        if (alive)
        {
            for (size_t i = own->children.size(); i-- > 0;)
                todo.push_back(walk_ent(own->children[i], NO_PARENT, 0));
        }
        while (!todo.empty())
        {
            const walk_ent cur = todo.back();
            todo.pop_back();
            CSE_Abstract* e = Level().Server->ID_to_entity(cur.id);
            if (!e)
                continue;
            if (cur.depth > 8 || count >= 0xfff0)
            {
                ++st.bad; // a loop or an absurd tree: stop here
                continue;
            }
            CObject* o = Level().Objects.net_Find(e->ID);
            CGameObject* go = o ? o->cast_game_object() : nullptr;
            CInventoryItem* ii = o ? smart_cast<CInventoryItem*>(o) : nullptr;
            if (!go)
                ++st.no_object;
            if (refresh && go)
            {
                auto sp = std::make_unique<NET_Packet>();
                u32 chunk = 0;
                sp->w_begin(M_SAVE_PACKET);
                sp->w_u16(e->ID);
                sp->w_chunk_open16(chunk);
                go->net_Save(*sp);
                sp->w_chunk_close16(chunk);
                if (sp->write_failed())
                {
                    ++st.bad;
                }
                else
                {
                    u16 skip_header;
                    sp->r_begin(skip_header);
                    Level().Server->Process_save(*sp, sc->ID);
                }
            }
            auto pk = std::make_unique<NET_Packet>();
            e->Spawn_Write(*pk, TRUE);
            if (pk->write_failed() || pk->B.count < 8 || pk->B.count > 0xffff)
            {
                ++st.bad;
                continue;
            }
            u8 iflags = 0;
            u16 mag = 0, chamber = 0;
            if (CSE_ALifeItemWeapon* sw = smart_cast<CSE_ALifeItemWeapon*>(e))
            {
                iflags |= IF_WEAPON;
                CWeapon* wp = o ? smart_cast<CWeapon*>(o) : nullptr;
                if (wp)
                {
                    mag = (u16)wp->GetAmmoElapsed();
                    chamber = (u16)wp->GetAmmoChamberElapsed();
                }
                else
                {
                    mag = sw->a_elapsed;
                    chamber = sw->a_chamber_elapsed;
                }
                ++st.weapons;
            }
            w.put8(iflags);
            w.put8(ii ? (u8)ii->CurrPlace() : 0xff);
            w.put8(ii ? (u8)ii->CurrSlot() : 0xff);
            w.put16(e->ID);
            w.put16(cur.parent); // COOP: nest1
            w.put16((u16)pk->B.count);
            w.raw(pk->B.data, pk->B.count);
            if (iflags & IF_WEAPON)
            {
                w.put16(mag);
                w.put16(chamber);
            }
            ++count;
            if (cur.parent != NO_PARENT)
                ++st.nested;
            if (!e->children.empty())
            {
                log_owner(ps->getName(), e);
                for (size_t k = e->children.size(); k-- > 0;)
                    todo.push_back(walk_ent(e->children[k], e->ID, cur.depth + 1));
            }
        }
        memcpy(&out[count_pos], &count, 2);
        if (st.nested)
        {
            flags |= F_HAS_NESTED; // COOP: nest1 (informational: the record holds items inside items)
            memcpy(&out[flags_pos], &flags, 2);
        }
        w.put32(fnv1a(out.data(), out.size()));
        st.items = count;
        st.bytes = (u32)out.size();
        return true;
    }

    struct item_view
    {
        u8 flags, place, slot;
        u16 src_id, size, mag, chamber;
        u16 parent; // COOP: nest1 (source id of the holder item, NO_PARENT = the player)
        const u8* blob;
    };

    struct view
    {
        u16 version, flags;
        char nick[128];
        s32 money;
        float pos[3], yaw, body[8];
        u8 active_slot;
        bool has_car; // COOP: seatsave1
        u16 car_id;
        u8 car_seat;
        char car_sec[64];
        float car_pos[3];
    };

    static bool parse(const u8* d, size_t n, view& v, xr_vector<item_view>& items, const char*& err)
    {
        items.clear();
        if (n < 4 + 2 + 2 + 4) { err = "too short"; return false; }
        u32 stored = 0;
        memcpy(&stored, d + n - 4, 4);
        if (stored != fnv1a(d, n - 4)) { err = "hash mismatch (record damaged)"; return false; }
        rd r(d, n - 4);
        if (r.get32() != MAGIC) { err = "bad magic"; return false; }
        v.version = r.get16();
        if (v.version < 1 || v.version > VERSION) { err = "unknown format version"; return false; } // COOP: nest1 (v1 and v2)
        v.flags = r.get16();
        if (!r.getstr(v.nick, sizeof(v.nick))) { err = "bad nick"; return false; }
        v.money = r.gets32();
        for (int i = 0; i < 3; ++i) v.pos[i] = r.getf();
        v.yaw = r.getf();
        for (int i = 0; i < 8; ++i) v.body[i] = r.getf();
        v.active_slot = r.get8();
        v.has_car = false; // COOP: seatsave1
        if (v.version >= 3 && r.get8())
        {
            v.car_id = r.get16();
            v.car_seat = r.get8();
            if (!r.getstr(v.car_sec, sizeof(v.car_sec))) { err = "bad car"; return false; }
            for (int i = 0; i < 3; ++i) v.car_pos[i] = r.getf();
            v.has_car = true;
        }
        const u16 count = r.get16();
        items.reserve(count);
        for (u16 i = 0; i < count && !r.bad; ++i)
        {
            item_view it;
            it.flags = r.get8();
            it.place = r.get8();
            it.slot = r.get8();
            it.src_id = r.get16();
            it.parent = (v.version >= 2) ? r.get16() : NO_PARENT; // COOP: nest1
            it.size = r.get16();
            it.blob = r.take(it.size);
            it.mag = it.chamber = 0;
            if (it.flags & IF_WEAPON)
            {
                it.mag = r.get16();
                it.chamber = r.get16();
            }
            if (r.bad || it.size < 8) break;
            items.push_back(it);
        }
        if (r.bad || items.size() != count) { err = "truncated item list"; return false; }
        for (size_t i = 0; i < items.size(); ++i) // COOP: nest1 -- the holder of an item comes before it in the list
        {
            if (items[i].parent == NO_PARENT)
                continue;
            bool found = false;
            for (size_t j = i; j-- > 0;)
                if (items[j].src_id == items[i].parent) { found = true; break; }
            if (!found) { err = "bad parent link"; return false; }
        }
        if (r.pos != r.n) { err = "unexpected bytes after the item list"; return false; }
        return true;
    }

    // ---- COOP: rec2 -- APPLY a record to a connected player (host only) ------------------------------------------------------------------
    // All checks run BEFORE anything is destroyed: a refused record changes nothing. Items are replaced as a whole (what is not in the record is removed).
    struct held_rec
    {
        char nick[64];
        xr_vector<u8> data;
        bool locked = false; // COOP: rec3 -- true: a snapshot must not overwrite this record (player offline / came back / read from a save file)
        u32 client_id = 0; // COOP: rec3 -- connection of the player when the record was taken (0 = unknown)
        bool seat_restore = false; // COOP: seatsave1 -- the record comes from a save file: seat the player again (a plain rejoin only appears beside the car)
    };

    static xr_vector<held_rec>& held()
    {
        static xr_vector<held_rec> h;
        return h;
    }

    static held_rec* held_find(const char* nick)
    {
        xr_vector<held_rec>& h = held();
        for (u32 i = 0; i < h.size(); ++i)
            if (0 == _stricmp(h[i].nick, nick))
                return &h[i];
        return nullptr;
    }

    enum { AP_ITEMS = 1, AP_MONEY = 2, AP_POS = 4, AP_BODY = 8, AP_SLOT = 16, AP_ALL = 31 };

    struct finder
    {
        const char* nick;
        ClientID host;
        xrClientData* found;
        void operator()(IClient* client)
        {
            xrClientData* cl = static_cast<xrClientData*>(client);
            if (!cl || !cl->ps || !cl->owner || found)
                return;
            if (nick[0] ? (0 == _stricmp(cl->ps->getName(), nick)) : (cl->ID == host))
                found = cl;
        }
    };

    // empty nick = the host player
    static xrClientData* find_player(const char* nick)
    {
        IClient* sc = Level().Server ? Level().Server->GetServerClient() : nullptr;
        if (!sc)
            return nullptr;
        finder f = { nick, sc->ID, nullptr };
        Level().Server->ForEachClientDo(f);
        return f.found;
    }

    static bool blob_section(const item_view& it, string64& nm)
    {
        nm[0] = 0;
        auto in = std::make_unique<NET_Packet>();
        if (it.size > sizeof(in->B.data))
            return false;
        CopyMemory(in->B.data, it.blob, it.size);
        in->B.count = it.size;
        u16 skip;
        in->r_begin(skip);
        in->r_stringZ(nm);
        return nm[0] != 0;
    }

    // every entity of the tree must be owned by the same client (Process_event_destroy asserts it) and every child id must resolve (a dangling id loops forever)
    static bool tree_ok(CSE_Abstract* e, xrClientData* owner, u32& below)
    {
        if (!e || !e->owner || e->owner != owner)
            return false;
        for (u32 i = 0; i < e->children.size(); ++i)
        {
            CSE_Abstract* c = Level().Server->ID_to_entity(e->children[i]);
            if (!c)
                return false;
            ++below;
            if (!tree_ok(c, owner, below))
                return false;
        }
        return true;
    }

    static bool apply_record(xrClientData* cl, const u8* d, size_t n, u32 parts)
    {
        const char* nick = cl->ps->getName();
        view v;
        xr_vector<item_view> items;
        const char* err = nullptr;
        if (!parse(d, n, v, items, err))
        {
            Msg("! [coop-rec2] %s: the record is refused: %s. Nothing changed.", nick, err ? err : "?");
            return false;
        }
        if (0 != _stricmp(v.nick, nick))
        {
            Msg("! [coop-rec2] the record belongs to '%s', not to '%s'. Nothing changed.", v.nick, nick);
            return false;
        }
        if (!(v.flags & F_ALIVE))
        {
            Msg("! [coop-rec2] %s: the record is of a dead player. Nothing changed.", nick);
            return false;
        }
        IClient* sc = Level().Server ? Level().Server->GetServerClient() : nullptr;
        if (!sc || !sc->flags.bLocal)
        {
            Msg("! [coop-rec2] no local server client. Nothing changed.");
            return false;
        }
        CSE_Abstract* own = cl->owner;
        CSE_ALifeCreatureActor* act = smart_cast<CSE_ALifeCreatureActor*>(own);
        if (!act || !act->g_Alive())
        {
            Msg("! [coop-rec2] %s is dead (or has no actor entity). Nothing changed.", nick);
            return false;
        }
        game_sv_GameState* g = Level().Server->game;

        // ---- checks (nothing is changed before all of them pass) ----
        if (parts & AP_ITEMS)
        {
            if (v.version < 2 && (v.flags & F_NESTED_SKIPPED)) // COOP: nest1 (v2 holds them)
            {
                Msg("! [coop-rec2] %s: the record has items inside containers that format v1 does not hold; applying the items would destroy them. Nothing changed.", nick);
                return false;
            }
            u32 below = 0;
            for (u32 i = 0; i < own->children.size(); ++i)
            {
                CSE_Abstract* e = Level().Server->ID_to_entity(own->children[i]);
                if (!e || !tree_ok(e, e->owner, below))
                {
                    Msg("! [coop-rec2] %s: an inventory item (id %u) has no owner client or a broken child list, it cannot be destroyed safely. Nothing changed.", nick, (u32)own->children[i]);
                    return false;
                }
            }
            if (below) // COOP: nest1 -- they are destroyed together with their owners (Process_event_destroy walks the children), the record brings its own
                Msg("* [coop-nest1] %s: the player carries %u item(s) inside other items, they are replaced together with their owners", nick, below);
            for (size_t i = 0; i < items.size(); ++i)
            {
                string64 nm;
                if (!blob_section(items[i], nm) || !pSettings->section_exist(nm))
                {
                    Msg("! [coop-rec2] %s: record item #%u has an unknown section '%s'. Nothing changed.", nick, (u32)i, nm);
                    return false;
                }
            }
        }

        // ---- items: destroy everything, then create from the record (slots first, then belt, then backpack) ----
        u32 destroyed = 0, created = 0, failed = 0;
        if (parts & AP_ITEMS)
        {
            xr_vector<u16> old_ids;
            for (u32 i = 0; i < own->children.size(); ++i)
                old_ids.push_back(own->children[i]);
            for (u32 i = 0; i < old_ids.size(); ++i)
            {
                CSE_Abstract* e = Level().Server->ID_to_entity(old_ids[i]);
                if (!e)
                    continue;
                NET_Packet P;
                P.w_begin(M_EVENT);
                P.w_u32(Device.dwTimeGlobal - 2 * NET_Latency);
                P.w_u16(GE_DESTROY);
                P.w_u16(old_ids[i]);
                Level().Server->Process_event_destroy(P, e->owner->ID, 0, old_ids[i], nullptr);
                ++destroyed;
            }
            // COOP: nest1 -- top-level items by place (slots, belt, backpack, the rest); the items inside an item follow it in the record and are created right after it
            xr_vector<u16> nid(items.size(), 0xffff);
            auto make_item = [&](size_t idx, u16 parent_id) -> bool
            {
                const item_view& it = items[idx];
                auto in = std::make_unique<NET_Packet>();
                CopyMemory(in->B.data, it.blob, it.size);
                in->B.count = it.size;
                u16 skip;
                in->r_begin(skip);
                string64 nm;
                in->r_stringZ(nm);
                CSE_Abstract* e2 = g->spawn_begin(nm);
                if (!e2)
                {
                    ++failed;
                    return false;
                }
                e2->Spawn_Read(*in);
                if (parent_id == own->ID && it.place == 1) // COOP: pdafix1 -- the PDA in the PDA slot belongs to the NEW body, or CPda::OnH_A_Chield leaves it switched off (no contacts, no dots)
                {
                    if (CSE_ALifeItemPDA* npda = smart_cast<CSE_ALifeItemPDA*>(e2))
                    {
                        if (npda->m_original_owner != own->ID)
                            Msg("* [coop-pdafix1] %s: the PDA of the record had the original owner %u, now %u", nick, (u32)npda->m_original_owner, (u32)own->ID);
                        npda->m_original_owner = own->ID;
                    }
                }
                e2->ID = 0xffff;
                e2->ID_Parent = parent_id;
                e2->ID_Phantom = 0xffff;
                e2->RespawnTime = 0;
                e2->s_RP = 0xFE;
                e2->s_flags.assign(M_SPAWN_OBJECT_LOCAL);
                if ((it.flags & IF_WEAPON) && it.chamber > 0)
                {
                    if (CSE_ALifeItemWeapon* sw = smart_cast<CSE_ALifeItemWeapon*>(e2))
                        sw->a_elapsed = (u16)(it.mag + it.chamber); // the spawn record has no chamber: the engine refills it from the magazine (see rt2)
                }
                CSE_Abstract* ne = g->spawn_end(e2, sc->ID);
                if (!ne)
                {
                    ++failed;
                    return false;
                }
                nid[idx] = ne->ID;
                ++created;
                return true;
            };
            for (int pass = 0; pass < 4; ++pass)
            {
                for (size_t i = 0; i < items.size(); ++i)
                {
                    const item_view& it = items[i];
                    if (it.parent != NO_PARENT)
                        continue;
                    const int ip = (it.place == 1) ? 0 : (it.place == 2) ? 1 : (it.place == 3) ? 2 : 3;
                    if (ip != pass)
                        continue;
                    make_item(i, own->ID);
                    // the content of this item: the following items that have a parent, up to the next top-level item (depth-first order)
                    for (size_t k = i + 1; k < items.size() && items[k].parent != NO_PARENT; ++k)
                    {
                        u16 pid = 0xffff;
                        for (size_t j = k; j-- > i;)
                            if (items[j].src_id == items[k].parent) { pid = nid[j]; break; }
                        if (pid == 0xffff)
                        {
                            ++failed; // the holder was not created
                            continue;
                        }
                        make_item(k, pid);
                    }
                }
            }
            Msg("* [coop-rec2] %s: items: destroyed=%u created=%u failed=%u (the record has %u)", nick, destroyed, created, failed, (u32)items.size());
            {
                u32 coop_inner = 0;
                for (size_t i = 0; i < items.size(); ++i)
                    if (items[i].parent != NO_PARENT)
                        ++coop_inner;
                if (coop_inner)
                    Msg("* [coop-nest1] %s: %u of the record items are inside other items", nick, coop_inner); // COOP: nest1
            }
        }

        // ---- money (the host's player state is the source of truth; every client copies it) ----
        if (parts & AP_MONEY)
        {
            if (game_sv_freemp* fm = smart_cast<game_sv_freemp*>(g))
            {
                const s32 before = cl->ps->money_for_round;
                fm->AddMoneyToPlayer(cl->ps, v.money - before);
                Msg("* [coop-rec2] %s: money %d -> %d (record %d)", nick, (int)before, (int)cl->ps->money_for_round, (int)v.money);
            }
        }

        // ---- position (the same event the engine uses to move a client: GE_MOVE_ACTOR) ----
        if (parts & AP_POS)
        {
            CObject* ao = Level().Objects.net_Find(own->ID);
            CActor* a = ao ? smart_cast<CActor*>(ao) : nullptr;
            if (a && a->H_Parent())
            {
                Msg("* [coop-rec2] %s: position skipped (the player is attached to something, a car?)", nick);
            }
            else
            {
                NET_Packet P;
                g->u_EventGen(P, GE_MOVE_ACTOR, own->ID);
                P.w_vec3(Fvector().set(v.pos[0], v.pos[1], v.pos[2]));
                P.w_vec3(Fvector().set(0.f, v.yaw, 0.f));
                g->u_EventSend(P);
                Msg("* [coop-rec2] %s: move event sent to (%.1f %.1f %.1f) yaw=%.2f", nick, v.pos[0], v.pos[1], v.pos[2], v.yaw);
            }
        }

        // ---- body (new event GE_COOP_SET_BODY, run by the owner client and by every copy) ----
        if (parts & AP_BODY)
        {
            NET_Packet P;
            g->u_EventGen(P, GE_COOP_SET_BODY, own->ID);
            for (int i = 0; i < 8; ++i)
                P.w_float(v.body[i]); // COOP: rec3 (the 8th float = bleeding)
            g->u_EventSend(P);
            Msg("* [coop-rec2] %s: body event sent: health=%.3f power=%.3f radiation=%.3f psy=%.3f sleepiness=%.3f satiety=%.3f thirst=%.3f",
                nick, v.body[0], v.body[1], v.body[2], v.body[3], v.body[4], v.body[5], v.body[6]);
        }

        // ---- active slot (after the items, the same event the inventory uses) ----
        if ((parts & AP_SLOT) && v.active_slot != 0xff)
        {
            NET_Packet P;
            g->u_EventGen(P, GEG_PLAYER_ACTIVATE_SLOT, own->ID);
            P.w_u16((u16)v.active_slot);
            g->u_EventSend(P);
            Msg("* [coop-rec2] %s: activate-slot event sent: slot %u", nick, (u32)v.active_slot);
        }
        Msg("* [coop-rec2] %s: apply done (parts mask %u). Wait 2-3 s, then run coop_record_compare", nick, parts);
        return true;
    }

    // ---- COOP: rec3 -- the STORE of player records, snapshots and the crash-safe journal file ----------------------------------------------
    // held() is the store (nick -> record), it lives as long as the process. coop_rec_tick (game thread, called by game_sv_freemp::Update) refreshes the record
    // of ONE online player per step (round robin), so the cost of a step does not grow with the number of players; every real save refreshes all of them
    // (Lua save_state -> level.coop_rec_snapshot). After a change the whole store is written to savedgames\coop\_journal.cpj (temp file + rename), so the
    // records survive a crash of the host. A record is LOCKED when a snapshot must not overwrite it: its player is offline, he came back with a new
    // connection, or it was read from a save file; rec4 applies it to the returning player and unlocks it.
    // The server handles the exit of a client in the NETWORK thread: nothing here may run there (and nothing does).
    static char g_slot[64] = { 0 };
    static const u32 JMAGIC = 0x314A5043; // "CPJ1"

    static bool coop_host()
    {
        return Level().Server && Level().Server->game && smart_cast<game_sv_freemp*>(Level().Server->game) != nullptr;
    }

    static bool check_text(const char* key, const u8* d, size_t n, char* out, size_t cap)
    {
        view v;
        xr_vector<item_view> items;
        const char* err = "";
        if (!parse(d, n, v, items, err))
        {
            _snprintf_s(out, cap, _TRUNCATE, "bad: %s", err);
            return false;
        }
        if (key && key[0] && 0 != _stricmp(v.nick, key))
        {
            _snprintf_s(out, cap, _TRUNCATE, "bad: the nick inside the record is '%s'", v.nick);
            return false;
        }
        _snprintf_s(out, cap, _TRUNCATE, "ok: alive=%d items=%u money=%d bytes=%u", (v.flags & F_ALIVE) ? 1 : 0, (u32)items.size(), (int)v.money, (u32)n);
        return true;
    }

    // ---- the journal file: magic, count, per record (nick, locked, size, bytes), FNV-1a of everything before it
    static bool journal_write()
    {
        xr_vector<held_rec>& h = held();
        xr_vector<u8> buf;
        wr w(buf);
        w.put32(JMAGIC);
        w.put32((u32)h.size());
        for (u32 i = 0; i < h.size(); ++i)
        {
            w.putstr(h[i].nick);
            w.put8(h[i].locked ? 1 : 0);
            w.put32((u32)h[i].data.size());
            if (!h[i].data.empty())
                w.raw(h[i].data.data(), h[i].data.size());
        }
        w.put32(fnv1a(buf.data(), buf.size()));
        string_path tmp, fin;
        FS.update_path(tmp, "$game_saves$", "coop\\_journal.tmp");
        FS.update_path(fin, "$game_saves$", "coop\\_journal.cpj");
        IWriter* f = FS.w_open(tmp);
        if (!f)
            return false;
        f->w(buf.data(), (u32)buf.size());
        FS.w_close(f);
        if (FS.file_length(tmp) != (int)buf.size())
            return false; // the temp file is incomplete: the old journal stays
        FS.file_rename(tmp, fin, true);
        return true;
    }

    // throttled: at most one write per 10 s unless forced
    static void journal_maybe(bool force)
    {
        static u32 s_last = 0;
        static bool s_failed_logged = false;
        if (!force && Device.dwTimeGlobal - s_last < 10000)
            return;
        s_last = Device.dwTimeGlobal;
        if (!journal_write())
        {
            if (!s_failed_logged)
                Msg("! [coop-rec3] could not write the journal file savedgames\\coop\\_journal.cpj (further failures are not logged)");
            s_failed_logged = true;
        }
    }

    static bool journal_check(char* text, size_t cap)
    {
        string_path fin;
        FS.update_path(fin, "$game_saves$", "coop\\_journal.cpj");
        IReader* r = FS.r_open(fin);
        if (!r)
        {
            _snprintf_s(text, cap, _TRUNCATE, "no journal file");
            return false;
        }
        xr_vector<u8> buf;
        const u8* p = static_cast<const u8*>(r->pointer());
        buf.assign(p, p + r->length());
        FS.r_close(r);
        if (buf.size() < 12)
        {
            _snprintf_s(text, cap, _TRUNCATE, "too short (%u bytes)", (u32)buf.size());
            return false;
        }
        u32 stored = 0;
        memcpy(&stored, buf.data() + buf.size() - 4, 4);
        if (stored != fnv1a(buf.data(), buf.size() - 4))
        {
            _snprintf_s(text, cap, _TRUNCATE, "hash mismatch (file damaged), %u bytes", (u32)buf.size());
            return false;
        }
        rd q(buf.data(), buf.size() - 4);
        if (q.get32() != JMAGIC)
        {
            _snprintf_s(text, cap, _TRUNCATE, "bad magic");
            return false;
        }
        const u32 count = q.get32();
        u32 good = 0, bad = 0;
        for (u32 i = 0; i < count && !q.bad; ++i)
        {
            char nick[128];
            if (!q.getstr(nick, sizeof(nick)))
                break;
            q.get8();
            const u32 sz = q.get32();
            const u8* rec = q.take(sz);
            if (!rec)
                break;
            char t[200];
            if (check_text(nick, rec, sz, t, sizeof(t)))
                ++good;
            else
                ++bad;
            Msg("*   [coop-rec3] journal record %s: %s", nick, t);
        }
        if (q.bad)
        {
            _snprintf_s(text, cap, _TRUNCATE, "file structure is broken");
            return false;
        }
        _snprintf_s(text, cap, _TRUNCATE, "ok: %u bytes, records=%u good=%u bad=%u", (u32)buf.size(), count, good, bad);
        return bad == 0;
    }

    // ---- snapshots
    static bool has_pending(const char* nick); // COOP: rec4a2 -- defined below (the join list)
    struct snap_scan
    {
        int only; // -2 = only list who is online, -1 = refresh every player, >= 0 = refresh only the player with this index among the online ones
        bool refresh;
        u32 updated, created, kept_locked, not_ready, failed, items;
        struct nick_t { char s[64]; };
        xr_vector<nick_t> online;
        snap_scan(int o, bool r) : only(o), refresh(r), updated(0), created(0), kept_locked(0), not_ready(0), failed(0), items(0) {}
        void operator()(IClient* client)
        {
            xrClientData* cl = static_cast<xrClientData*>(client);
            if (!cl || !cl->ps || !cl->flags.bConnected)
                return;
            const char* nick = cl->ps->getName();
            if (!nick || !nick[0] || xr_strlen(nick) > 60)
                return;
            const int my = (int)online.size();
            nick_t nt;
            strncpy_s(nt.s, sizeof(nt.s), nick, _TRUNCATE);
            online.push_back(nt);
            if (only == -2 || (only >= 0 && my != only))
                return;
            // not an actor yet (connecting, spectator) or his object is not created on the host yet: keep what we hold
            if (!cl->owner || !smart_cast<CSE_ALifeCreatureActor*>(cl->owner) || !Level().Objects.net_Find(cl->owner->ID))
            {
                ++not_ready;
                return;
            }
            held_rec* h = held_find(nick);
            // COOP: rec4a2 -- his join is not finished: join_one decides (a newcomer gets the start money, a returning player his record). A snapshot that makes the first record
            // before it would turn a newcomer into "his record is live: nothing to restore" and he would get no start money.
            if (!h && has_pending(nick))
            {
                ++not_ready;
                return;
            }
            const u32 cid = cl->ID.value();
            if (h && !h->locked && h->client_id && h->client_id != cid)
            {
                h->locked = true;
                Msg("* [coop-rec3] %s came back with a new connection: his held record is LOCKED (kept as it was)", nick);
            }
            if (h && h->locked)
            {
                ++kept_locked;
                return;
            }
            xr_vector<u8> rec;
            stats st;
            if (!build(cl, rec, st, refresh))
            {
                ++failed;
                return;
            }
            if (!h)
            {
                held_rec nh;
                strncpy_s(nh.nick, sizeof(nh.nick), nick, _TRUNCATE);
                held().push_back(nh);
                h = held_find(nick);
                ++created;
                Msg("* [coop-rec3] first record of %s: %u bytes, %u items", nick, st.bytes, st.items);
            }
            h->data.swap(rec);
            h->seat_restore = false; // COOP: seatsave1
            h->client_id = cid;
            ++updated;
            items += st.items;
        }
    };

    // a record whose player is not connected is locked (his last snapshot is what the save keeps for him)
    static void lock_offline(const snap_scan& s)
    {
        xr_vector<held_rec>& h = held();
        for (u32 i = 0; i < h.size(); ++i)
        {
            if (h[i].locked)
                continue;
            bool on = false;
            for (u32 j = 0; j < s.online.size(); ++j)
            {
                if (0 == _stricmp(s.online[j].s, h[i].nick))
                {
                    on = true;
                    break;
                }
            }
            if (!on)
            {
                h[i].locked = true;
                Msg("* [coop-rec3] %s is not connected: his held record is LOCKED (%u bytes)", h[i].nick, (u32)h[i].data.size());
            }
        }
    }

    // every online player (a real save). Returns the number of records refreshed.
    static u32 snapshot_all(bool refresh)
    {
        if (!coop_host())
            return 0;
        snap_scan s(-1, refresh);
        Level().Server->ForEachClientDo(s);
        lock_offline(s);
        journal_maybe(true);
        return s.updated;
    }

    // ONE online player (round robin). Returns the number of online players.
    static u32 snapshot_step(u32 cursor) // COOP: rec4a -- the caller (coop_rec_tick) keeps the cursor: one player per call
    {
        snap_scan who(-2, false);
        Level().Server->ForEachClientDo(who);
        lock_offline(who);
        const u32 n = (u32)who.online.size();
        if (!n)
            return 0;
        if (cursor >= n)
            return n; // the number of players dropped since the last step: this round is over
        snap_scan s((int)cursor, true);
        Level().Server->ForEachClientDo(s);
        if (s.updated || s.created)
            journal_maybe(false);
        return n;
    }
    // ---- COOP: worldinfo1 -- the SHARED STORY (Nikita 2026-12-11, variant 2) -------------------------------------------------------------------
    // The info portions of a player live in the registry of HIS OBJECT (by entity id): a load, a death + respawn or a late join gives a new body an empty list, and the Kord scripts
    // hand out the same entries again. The host keeps ONE set of info portions for the whole world:
    //  * every info a player receives or loses (CInventoryOwner::OnReceiveInfo / OnDisableInfo -> coop_world_info_changed, host only, players only) changes the set and goes
    //    to every other player (CInventoryOwner::TransferInfo on his object; the receiver ignores what it already has);
    //  * a new body gets the whole set: wi_schedule (on_respawn) -> wi_tick sends it twice (a moment after the spawn, and 6 s later: his machine may not have the object yet);
    //  * the set is part of the world save: coop_saves.script puts level.coop_world_infos_get() into *.scop_data, a load puts it back (coop_world_infos_put).
    // Tasks are not covered here (CGameTaskManager is per machine).
    static xr_vector<shared_str>& world_infos()
    {
        static xr_vector<shared_str> v;
        return v;
    }
    static bool g_wi_busy = false; // our own transfers must not come back into the set
    static u32 g_wi_logged = 0;
    static bool g_wi_mirrored = false; // COOP: npcfix3 -- the shared story was copied into the A-Life hero (entity 0) since the last load / new game

    struct wi_scan
    {
        xr_vector<u16> ids;
        void operator()(IClient* client)
        {
            xrClientData* cl = static_cast<xrClientData*>(client);
            if (!cl || !cl->ps || !cl->flags.bConnected || !cl->owner)
                return;
            if (!smart_cast<CSE_ALifeCreatureActor*>(cl->owner))
                return;
            if (!Level().Objects.net_Find(cl->owner->ID))
                return;
            ids.push_back(cl->owner->ID);
        }
    };

    // COOP: sleep2 -- the state of one body, not the story. Sharing them made two bodies echo "give/disable" forever (85000 log lines).
    static bool wi_personal(const shared_str& info)
    {
        return !xr_strcmp(info.c_str(), "actor_is_sleeping") || !xr_strcmp(info.c_str(), "sleep_active");
    }

    static void wi_changed(const CActor* who, shared_str info, bool add)
    {
        if (wi_personal(info))
        {
            coop_alife_story_info(info.c_str(), add);
            return;
        }
        xr_vector<shared_str>& v = world_infos();
        u32 at = (u32)-1;
        for (u32 i = 0; i < v.size(); ++i)
        {
            if (v[i] == info)
            {
                at = i;
                break;
            }
        }
        if (add)
        {
            if (at == (u32)-1)
            {
                v.push_back(info);
                if (g_wi_logged < 80)
                {
                    ++g_wi_logged;
                    Msg("* [coop-worldinfo] + %s (actor id=%u; %u info portion(s) in the shared story)", info.c_str(), (u32)who->ID(), (u32)v.size());
                }
            }
        }
        else if (at != (u32)-1)
        {
            v.erase(v.begin() + at);
            Msg("* [coop-worldinfo] - %s (actor id=%u; %u left)", info.c_str(), (u32)who->ID(), (u32)v.size());
        }
        coop_alife_story_info(info.c_str(), add); // COOP: npcfix2 -- has_alife_info() of Cord's logic reads entity 0, the dialogs write the player body
        if (!Level().Server)
            return;
        wi_scan s;
        Level().Server->ForEachClientDo(s);
        g_wi_busy = true;
        for (u32 i = 0; i < s.ids.size(); ++i)
        {
            if (s.ids[i] == who->ID())
                continue;
            if (CActor* o = smart_cast<CActor*>(Level().Objects.net_Find(s.ids[i])))
                o->TransferInfo(info, add);
        }
        g_wi_busy = false;
    }

    static u32 wi_deliver(CActor* a)
    {
        xr_vector<shared_str>& v = world_infos();
        if (v.empty() || !a)
            return 0;
        g_wi_busy = true;
        for (u32 i = 0; i < v.size(); ++i)
            a->TransferInfo(v[i], true);
        g_wi_busy = false;
        return (u32)v.size();
    }

    struct wi_job
    {
        char nick[64];
        u32 client_id;
        u32 due;
        u32 tries;
        u32 stage;
    };
    static xr_vector<wi_job>& wi_jobs()
    {
        static xr_vector<wi_job> j;
        return j;
    }
    static xrCriticalSection& wi_cs()
    {
        static xrCriticalSection cs;
        return cs;
    }

    static void wi_clear()
    {
        world_infos().clear();
        g_wi_logged = 0;
        g_wi_mirrored = false; // COOP: npcfix3
        xrCriticalSectionGuard guard(wi_cs());
        wi_jobs().clear();
    }

    // a player spawned (the first spawn, after a death): his new body gets the shared story
    static void wi_schedule(xrClientData* cl)
    {
        if (!cl || !cl->ps)
            return;
        const char* nick = cl->ps->getName();
        if (!nick || !nick[0] || xr_strlen(nick) > 60)
            return;
        xrCriticalSectionGuard guard(wi_cs());
        xr_vector<wi_job>& j = wi_jobs();
        for (u32 i = 0; i < j.size(); ++i)
        {
            if (0 == _stricmp(j[i].nick, nick))
            {
                j.erase(j.begin() + i);
                break;
            }
        }
        wi_job e;
        strncpy_s(e.nick, sizeof(e.nick), nick, _TRUNCATE);
        e.client_id = cl->ID.value();
        e.due = Device.dwTimeGlobal + 700;
        e.tries = 0;
        e.stage = 0;
        j.push_back(e);
    }

    // game thread (coop_rec_tick)
    static void wi_tick()
    {
        xr_vector<wi_job> due;
        {
            xrCriticalSectionGuard guard(wi_cs());
            xr_vector<wi_job>& j = wi_jobs();
            if (j.empty())
                return;
            for (u32 i = 0; i < j.size();)
            {
                if (Device.dwTimeGlobal >= j[i].due)
                {
                    due.push_back(j[i]);
                    j.erase(j.begin() + i);
                }
                else
                    ++i;
            }
        }
        for (u32 i = 0; i < due.size(); ++i)
        {
            wi_job e = due[i];
            xrClientData* cl = find_player(e.nick);
            if (!cl || cl->ID.value() != e.client_id)
                continue; // gone, or he reconnected (the newer spawn made a newer job)
            CSE_ALifeCreatureActor* act = smart_cast<CSE_ALifeCreatureActor*>(cl->owner);
            CActor* a = (act && act->g_Alive()) ? smart_cast<CActor*>(Level().Objects.net_Find(act->ID)) : nullptr;
            bool again = false;
            if (!a)
            {
                if (e.tries < 60)
                {
                    ++e.tries;
                    e.due = Device.dwTimeGlobal + 250;
                    again = true;
                }
            }
            else
            {
                const u32 n = wi_deliver(a);
                if (n)
                    Msg("* [coop-worldinfo] %s: %u info portion(s) of the shared story sent to his body (stage %u, actor id=%u)", e.nick, n, e.stage, (u32)act->ID);
                if (e.stage == 0)
                {
                    e.stage = 1;
                    e.tries = 0;
                    e.due = Device.dwTimeGlobal + 6000;
                    again = true;
                }
            }
            if (again)
            {
                xrCriticalSectionGuard guard(wi_cs());
                wi_jobs().push_back(e);
            }
        }
    }
    // ---- COOP: corpse1 -- (the probe commands are removed; the job queue below is used by corpse2) PROBE of the player corpse that is kept in the saved world (Nikita 2026-12-11, variant "V") ----------------------------------------
    // A corpse of a player is an ordinary server entity (mp_actor, health <= 0, owner = the server client) with the items as children; the engine already sends such a body to a
    // late joiner. The probe makes one by hand WITHOUT the A-Life registry (a registered CSE_ALifeCreatureActor can become THE hero of A-Life, see CALifeGraphRegistry::update).
    struct cp_job
    {
        u16 id;
        u32 due;
        u32 born;
        u32 stage;
        u32 expect;
    };
    static xr_vector<cp_job>& cp_jobs()
    {
        static xr_vector<cp_job> j;
        return j;
    }

    static void cp_describe(const char* what, CActor* a, u32 expect)
    {
        const Fvector& p = a->Position();
        Msg("* [coop-corpse] %s: id=%u alive=%d pos=(%.1f %.1f %.1f) items on the host=%u (expected %u) allow_remove=%d local=%d", what, (u32)a->ID(), a->g_Alive() ? 1 : 0, p.x, p.y, p.z,
            (u32)a->inventory().m_all.size(), expect, a->m_bAllowDeathRemove ? 1 : 0, a->Local() ? 1 : 0);
    }

    // game thread (coop_rec_tick): the body appears on the host a moment after spawn_end
    static void cp_tick()
    {
        xr_vector<cp_job>& j = cp_jobs();
        for (u32 i = 0; i < j.size();)
        {
            cp_job& e = j[i];
            if (Device.dwTimeGlobal < e.due)
            {
                ++i;
                continue;
            }
            CActor* a = smart_cast<CActor*>(Level().Objects.net_Find(e.id));
            if (!a)
            {
                if (Device.dwTimeGlobal - e.born > 15000)
                {
                    Msg("! [coop-corpse] probe: body %u did not appear on the host within 15 s", (u32)e.id);
                    j.erase(j.begin() + i);
                    continue;
                }
                e.due = Device.dwTimeGlobal + 250;
                ++i;
                continue;
            }
            if (e.stage == 0)
            {
                a->set_death_time();
                a->m_bAllowDeathRemove = true; // the same two lines as game_sv_mp::AllowDeadBodyRemove: the corpse is removed after it was empty for 5 minutes (coop_corpse_can_remove)
                cp_describe("probe: the body appeared", a, e.expect);
                e.stage = 1;
                e.due = Device.dwTimeGlobal + 3000;
                ++i;
                continue;
            }
            cp_describe("probe: 3 s later", a, e.expect);
            j.erase(j.begin() + i);
        }
    }

    // ---- COOP: corpse2 -- the corpses of the players are kept in the saved world (Nikita 2026-12-11, variant "V", the safe way) ------------------------------------
    // A dead player body (CActorMP, health <= 0) with all its items is NOT in the A-Life registry (a registered CSE_ALifeCreatureActor may become THE hero of A-Life, see
    // CALifeGraphRegistry::update), so the world save does not know it. The save callback (coop_saves.script -> level.coop_corpses_get) writes every such body with its items into ONE
    // binary string (m_data.coop_saves.corpses): the spawn packet of the body and the item list in the format of a player record (see build()). A load puts the string back
    // (level.coop_corpses_put). When the first player spawns, every corpse is created again by an ordinary spawn, one per 0.4 s: dead, owned by the server client, NOT a player body --
    // exactly what the probe corpse1 does. The engine adds its own supplies to a new body (one more bolt): a look 2.5 s and 6 s later destroys what exceeds the saved list.
    static const u32 CMAGIC = 0x31435043; // "CPC1"
    static const u16 CVERSION = 2; // COOP: corpse3 -- version 2 adds the displayed name of the body (version 1 is still read)

    struct cr_item
    {
        u8 flags, place, slot;
        u16 src_id, parent, mag, chamber;
        xr_vector<u8> blob;
    };
    struct cr_body
    {
        u16 old_id;
        xr_string name; // COOP: corpse3 -- the displayed name of the body (the nick of a player), empty = keep the name of the saved entity
        xr_vector<u8> blob;
        xr_vector<cr_item> items;
    };
    static xr_vector<cr_body>& cr_held()
    {
        static xr_vector<cr_body> v;
        return v;
    }
    struct cr_state
    {
        u32 next, done, due;
        bool active;
    };
    static cr_state g_cr = { 0, 0, 0, false };
    struct cr_trim
    {
        u16 body;
        u32 due, stage;
        xr_vector<xr_string> want; // the sections of the top-level items of the saved list (with repeats)
    };
    static xr_vector<cr_trim>& cr_trims()
    {
        static xr_vector<cr_trim> v;
        return v;
    }

    // COOP: corpse4 -- the host looks at a restored body again and again (see cr_name_tick)
    struct cr_name
    {
        u16 body;
        xr_string name; // the saved displayed name
        u32 due, stage;
    };
    static xr_vector<cr_name>& cr_names()
    {
        static xr_vector<cr_name> v;
        return v;
    }

    static void cr_clear()
    {
        cr_held().clear();
        cr_trims().clear();
        cr_names().clear(); // COOP: corpse4
        g_cr.next = g_cr.done = g_cr.due = 0;
        g_cr.active = false;
    }

    // SAVE: all dead player bodies with all their items. The state of every item is refreshed from its game object first (net_Save -> Process_save), like build() does.
    static u32 cr_collect(xr_vector<u8>& out, u32& n_items, u32& n_bad)
    {
        out.clear();
        n_items = n_bad = 0;
        if (!Level().Server)
            return 0;
        IClient* sc = Level().Server->GetServerClient();
        if (!sc)
            return 0;
        xr_vector<u16> ids;
        for (u32 i = 0, c = Level().Objects.o_count(); i < c; ++i)
        {
            CActor* a = smart_cast<CActor*>(Level().Objects.o_get_by_iterator(i));
            if (!a || !smart_cast<CActorMP*>(a) || a->g_Alive())
                continue;
            ids.push_back(a->ID());
        }
        wr w(out);
        w.put32(CMAGIC);
        w.put16(CVERSION);
        const size_t count_pos = out.size();
        w.put16(0);
        u16 nb = 0;
        for (u32 bi = 0; bi < ids.size() && nb < 0xfff0; ++bi)
        {
            CSE_Abstract* e = Level().Server->ID_to_entity(ids[bi]);
            CActor* a = smart_cast<CActor*>(Level().Objects.net_Find(ids[bi]));
            if (!e || !a || e->ID_Parent != 0xffff)
                continue;
            e->o_Position.set(a->Position()); // the body is written where it lies now
            auto pk = std::make_unique<NET_Packet>();
            e->Spawn_Write(*pk, TRUE);
            if (pk->write_failed() || pk->B.count < 8 || pk->B.count > 0xffff)
            {
                ++n_bad;
                continue;
            }
            u8 nlen = 0; // COOP: corpse3 -- the name the body shows now (a live player has his nick there)
            const char* nmp = "";
            if (CInventoryOwner* nio = smart_cast<CInventoryOwner*>(a))
            {
                nmp = nio->Name();
                if (!nmp || strstr(nmp, ":lname_") || xr_strlen(nmp) > 120)
                    nmp = "";
                nlen = (u8)xr_strlen(nmp);
            }
            w.put16(e->ID);
            w.put8(nlen);
            if (nlen)
                w.raw(nmp, nlen);
            w.put16((u16)pk->B.count);
            w.raw(pk->B.data, pk->B.count);
            const size_t icount_pos = out.size();
            w.put16(0);
            u16 count = 0;
            xr_vector<walk_ent> todo;
            for (size_t i = e->children.size(); i-- > 0;)
                todo.push_back(walk_ent(e->children[i], NO_PARENT, 0));
            while (!todo.empty())
            {
                const walk_ent cur = todo.back();
                todo.pop_back();
                CSE_Abstract* ie = Level().Server->ID_to_entity(cur.id);
                if (!ie)
                    continue;
                if (cur.depth > 8 || count >= 0xfff0)
                {
                    ++n_bad;
                    continue;
                }
                CObject* o = Level().Objects.net_Find(ie->ID);
                CGameObject* go = o ? o->cast_game_object() : nullptr;
                CInventoryItem* ii = o ? smart_cast<CInventoryItem*>(o) : nullptr;
                if (go)
                {
                    auto sp = std::make_unique<NET_Packet>();
                    u32 chunk = 0;
                    sp->w_begin(M_SAVE_PACKET);
                    sp->w_u16(ie->ID);
                    sp->w_chunk_open16(chunk);
                    go->net_Save(*sp);
                    sp->w_chunk_close16(chunk);
                    if (sp->write_failed())
                    {
                        ++n_bad;
                    }
                    else
                    {
                        u16 skip_header;
                        sp->r_begin(skip_header);
                        Level().Server->Process_save(*sp, sc->ID);
                    }
                }
                auto ip = std::make_unique<NET_Packet>();
                ie->Spawn_Write(*ip, TRUE);
                if (ip->write_failed() || ip->B.count < 8 || ip->B.count > 0xffff)
                {
                    ++n_bad;
                    continue;
                }
                u8 iflags = 0;
                u16 mag = 0, chamber = 0;
                if (CSE_ALifeItemWeapon* sw = smart_cast<CSE_ALifeItemWeapon*>(ie))
                {
                    iflags |= IF_WEAPON;
                    CWeapon* wp = o ? smart_cast<CWeapon*>(o) : nullptr;
                    if (wp)
                    {
                        mag = (u16)wp->GetAmmoElapsed();
                        chamber = (u16)wp->GetAmmoChamberElapsed();
                    }
                    else
                    {
                        mag = sw->a_elapsed;
                        chamber = sw->a_chamber_elapsed;
                    }
                }
                w.put8(iflags);
                w.put8(ii ? (u8)ii->CurrPlace() : 0xff);
                w.put8(ii ? (u8)ii->CurrSlot() : 0xff);
                w.put16(ie->ID);
                w.put16(cur.parent);
                w.put16((u16)ip->B.count);
                w.raw(ip->B.data, ip->B.count);
                if (iflags & IF_WEAPON)
                {
                    w.put16(mag);
                    w.put16(chamber);
                }
                ++count;
                for (size_t k = ie->children.size(); k-- > 0;)
                    todo.push_back(walk_ent(ie->children[k], ie->ID, cur.depth + 1));
            }
            memcpy(&out[icount_pos], &count, 2);
            n_items += count;
            ++nb;
        }
        memcpy(&out[count_pos], &nb, 2);
        w.put32(fnv1a(out.data(), out.size()));
        return nb;
    }

    static bool cr_parse(const u8* d, size_t n, xr_vector<cr_body>& out, const char*& err)
    {
        out.clear();
        if (!d || n < 4 + 2 + 2 + 4)
        {
            err = "too short";
            return false;
        }
        u32 stored = 0;
        memcpy(&stored, d + n - 4, 4);
        if (stored != fnv1a(d, n - 4))
        {
            err = "hash mismatch (data damaged)";
            return false;
        }
        rd r(d, n - 4);
        if (r.get32() != CMAGIC)
        {
            err = "bad magic";
            return false;
        }
        const u16 ver = r.get16();
        if (ver != 1 && ver != CVERSION)
        {
            err = "unknown format version";
            return false;
        }
        const u16 nb = r.get16();
        for (u16 b = 0; b < nb && !r.bad; ++b)
        {
            out.push_back(cr_body());
            cr_body& cb = out.back();
            cb.old_id = r.get16();
            if (ver >= 2) // COOP: corpse3
            {
                const u8 nl = r.get8();
                const u8* np = r.take(nl);
                if (!np)
                {
                    err = "bad name";
                    return false;
                }
                if (nl)
                    cb.name.assign(reinterpret_cast<const char*>(np), nl);
            }
            const u16 bs = r.get16();
            const u8* bp = r.take(bs);
            if (!bp || bs < 8)
            {
                err = "bad body";
                return false;
            }
            cb.blob.assign(bp, bp + bs);
            const u16 ic = r.get16();
            for (u16 i = 0; i < ic && !r.bad; ++i)
            {
                cr_item it;
                it.flags = r.get8();
                it.place = r.get8();
                it.slot = r.get8();
                it.src_id = r.get16();
                it.parent = r.get16();
                const u16 sz = r.get16();
                const u8* ip = r.take(sz);
                it.mag = it.chamber = 0;
                if (it.flags & IF_WEAPON)
                {
                    it.mag = r.get16();
                    it.chamber = r.get16();
                }
                if (!ip || sz < 8 || r.bad)
                {
                    err = "bad item";
                    return false;
                }
                it.blob.assign(ip, ip + sz);
                cb.items.push_back(it);
            }
            if (r.bad || cb.items.size() != ic)
            {
                err = "truncated item list";
                return false;
            }
            for (size_t i = 0; i < cb.items.size(); ++i) // the holder of an item comes before it
            {
                if (cb.items[i].parent == NO_PARENT)
                    continue;
                bool found = false;
                for (size_t j = i; j-- > 0;)
                {
                    if (cb.items[j].src_id == cb.items[i].parent)
                    {
                        found = true;
                        break;
                    }
                }
                if (!found)
                {
                    err = "bad parent link";
                    return false;
                }
            }
        }
        if (r.bad || out.size() != nb)
        {
            err = "truncated";
            return false;
        }
        if (r.pos != r.n)
        {
            err = "unexpected bytes after the last corpse";
            return false;
        }
        return true;
    }

    static bool cr_section(const xr_vector<u8>& blob, string64& nm)
    {
        nm[0] = 0;
        auto in = std::make_unique<NET_Packet>();
        if (blob.size() > sizeof(in->B.data))
            return false;
        CopyMemory(in->B.data, blob.data(), blob.size());
        in->B.count = (u32)blob.size();
        u16 skip;
        in->r_begin(skip);
        in->r_stringZ(nm);
        return nm[0] != 0;
    }

    // LOAD: one corpse = the body (dead, server-owned) and its items, like SpawnItemToActor / make_item do it
    static bool cr_restore_one(const cr_body& b)
    {
        IClient* sc = Level().Server ? Level().Server->GetServerClient() : nullptr;
        game_sv_GameState* g = Level().Server ? Level().Server->game : nullptr;
        if (!sc || !g || !sc->flags.bLocal)
        {
            Msg("! [coop-corpse2] no local server client: corpse %u was not created", (u32)b.old_id);
            return false;
        }
        string64 nm;
        if (!cr_section(b.blob, nm) || !pSettings->section_exist(nm))
        {
            Msg("! [coop-corpse2] corpse %u: unknown section '%s', not created", (u32)b.old_id, nm);
            return false;
        }
        auto in = std::make_unique<NET_Packet>();
        CopyMemory(in->B.data, b.blob.data(), b.blob.size());
        in->B.count = (u32)b.blob.size();
        u16 skip;
        in->r_begin(skip);
        string64 nm2;
        in->r_stringZ(nm2);
        CSE_Abstract* E = g->spawn_begin(nm);
        if (!E)
            return false;
        E->Spawn_Read(*in);
        if (!b.name.empty()) // COOP: corpse3 -- the name the body had (the nick of a player); every machine reads it from the spawn packet
        {
            if (CSE_ALifeTraderAbstract* ntr = smart_cast<CSE_ALifeTraderAbstract*>(E))
            {
                ntr->m_character_name_raw = b.name;
                ntr->m_character_name = b.name;
            }
        }
        CSE_ALifeCreatureActor* pA = smart_cast<CSE_ALifeCreatureActor*>(E);
        if (!pA || pA->g_Alive())
        {
            Msg("! [coop-corpse2] corpse %u is not a dead actor body: refused (nothing created)", (u32)b.old_id);
            F_entity_Destroy(E);
            return false;
        }
        E->ID = 0xffff;
        E->ID_Parent = 0xffff;
        E->ID_Phantom = 0xffff;
        E->RespawnTime = 0;
        E->s_RP = 0xFE;
        E->s_flags.assign(M_SPAWN_OBJECT_LOCAL); // owned by the server client, NOT a player body (no M_SPAWN_OBJECT_ASPLAYER)
        CSE_Abstract* body = g->spawn_end(E, sc->ID);
        if (!body)
        {
            Msg("! [coop-corpse2] corpse %u: spawn_end gave no entity", (u32)b.old_id);
            return false;
        }
        xr_vector<u16> nid(b.items.size(), 0xffff);
        xr_vector<xr_string> want;
        u32 created = 0, failed = 0;
        for (size_t i = 0; i < b.items.size(); ++i)
        {
            const cr_item& it = b.items[i];
            u16 parent_id = body->ID;
            if (it.parent != NO_PARENT)
            {
                parent_id = 0xffff;
                for (size_t j = i; j-- > 0;)
                {
                    if (b.items[j].src_id == it.parent)
                    {
                        parent_id = nid[j];
                        break;
                    }
                }
                if (parent_id == 0xffff)
                {
                    ++failed; // the holder was not created
                    continue;
                }
            }
            string64 inm;
            if (!cr_section(it.blob, inm) || !pSettings->section_exist(inm))
            {
                ++failed;
                continue;
            }
            auto in2 = std::make_unique<NET_Packet>();
            CopyMemory(in2->B.data, it.blob.data(), it.blob.size());
            in2->B.count = (u32)it.blob.size();
            u16 skip2;
            in2->r_begin(skip2);
            string64 inm2;
            in2->r_stringZ(inm2);
            CSE_Abstract* e2 = g->spawn_begin(inm);
            if (!e2)
            {
                ++failed;
                continue;
            }
            e2->Spawn_Read(*in2);
            e2->ID = 0xffff;
            e2->ID_Parent = parent_id;
            e2->ID_Phantom = 0xffff;
            e2->RespawnTime = 0;
            e2->s_RP = 0xFE;
            e2->s_flags.assign(M_SPAWN_OBJECT_LOCAL);
            if ((it.flags & IF_WEAPON) && it.chamber > 0)
            {
                if (CSE_ALifeItemWeapon* sw = smart_cast<CSE_ALifeItemWeapon*>(e2))
                    sw->a_elapsed = (u16)(it.mag + it.chamber); // the spawn record has no chamber: the engine refills it from the magazine
            }
            CSE_Abstract* ne = g->spawn_end(e2, sc->ID);
            if (!ne)
            {
                ++failed;
                continue;
            }
            nid[i] = ne->ID;
            ++created;
            if (it.parent == NO_PARENT)
                want.push_back(xr_string(inm));
        }
        Msg("* [coop-corpse2] corpse restored: old id=%u -> new id=%u (%s, name=%s), %u of %u item(s) created, %u failed", (u32)b.old_id, (u32)body->ID, nm, b.name.empty() ? "(entity's own)" : b.name.c_str(), created, (u32)b.items.size(), failed);
        cp_job j; // the host sets the death time and allows the removal of the empty corpse (like game_sv_mp::AllowDeadBodyRemove), and logs what it sees
        j.id = body->ID;
        j.born = Device.dwTimeGlobal;
        j.due = Device.dwTimeGlobal + 300;
        j.stage = 0;
        j.expect = created;
        cp_jobs().push_back(j);
        cr_trim t;
        t.body = body->ID;
        t.due = Device.dwTimeGlobal + 2500;
        t.stage = 0;
        t.want = want;
        cr_trims().push_back(t);
        if (!b.name.empty()) // COOP: corpse4 -- the host checks the name of the body (cr_name_tick)
        {
            cr_name nn;
            nn.body = body->ID;
            nn.name = b.name;
            nn.due = Device.dwTimeGlobal + 1500;
            nn.stage = 0;
            cr_names().push_back(nn);
        }
        return true;
    }

    // the engine gives a new body its own supplies (one bolt): what exceeds the saved list is destroyed (two looks)
    static void cr_trim_tick()
    {
        xr_vector<cr_trim>& t = cr_trims();
        for (u32 i = 0; i < t.size();)
        {
            cr_trim& e = t[i];
            if (Device.dwTimeGlobal < e.due)
            {
                ++i;
                continue;
            }
            CSE_Abstract* body = Level().Server->ID_to_entity(e.body);
            if (!body)
            {
                t.erase(t.begin() + i);
                continue;
            }
            xr_vector<u16> hid;
            xr_vector<xr_string> hsec;
            for (u32 k = 0; k < body->children.size(); ++k)
            {
                CSE_Abstract* c = Level().Server->ID_to_entity(body->children[k]);
                if (!c)
                    continue;
                hid.push_back(c->ID);
                hsec.push_back(xr_string(c->s_name.c_str()));
            }
            xr_vector<u8> dead(hid.size(), 0);
            u32 trimmed = 0;
            for (size_t k = hid.size(); k-- > 0;)
            {
                u32 want = 0, have = 0;
                for (size_t q = 0; q < e.want.size(); ++q)
                    if (e.want[q] == hsec[k])
                        ++want;
                for (size_t q = 0; q < hid.size(); ++q)
                    if (!dead[q] && hsec[q] == hsec[k])
                        ++have;
                if (have <= want)
                    continue;
                CSE_Abstract* ce = Level().Server->ID_to_entity(hid[k]);
                u32 below = 0;
                if (!ce || !ce->owner || !tree_ok(ce, ce->owner, below))
                {
                    Msg("! [coop-corpse2] body %u: surplus item %u (%s) cannot be destroyed safely, left as it is", (u32)e.body, (u32)hid[k], hsec[k].c_str());
                    continue;
                }
                NET_Packet P;
                P.w_begin(M_EVENT);
                P.w_u32(Device.dwTimeGlobal - 2 * NET_Latency);
                P.w_u16(GE_DESTROY);
                P.w_u16(hid[k]);
                Level().Server->Process_event_destroy(P, ce->owner->ID, 0, hid[k], nullptr);
                dead[k] = 1;
                ++trimmed;
            }
            Msg("* [coop-corpse2] body %u (look %u): %u item(s) on the body, %u surplus item(s) destroyed", (u32)e.body, e.stage + 1, (u32)hid.size(), trimmed);
            if (e.stage == 0)
            {
                e.stage = 1;
                e.due = Device.dwTimeGlobal + 3500;
                ++i;
            }
            else
                t.erase(t.begin() + i);
        }
    }

    // COOP: corpse4 -- the name of a restored corpse must be the saved one (the nick of a player). The spawn packet carries it (corpse3) and the clients show it, but the host showed a random
    // stalker name (the server entity and the clients have the right one; the cause on the host is NOT found, probably the old name of the saved blob). The host looks at
    // the body 4 times (1.5 s, 6 s, 20 s, 45 s after it was created) and puts the saved name back when it differs (the test of 2026-12-11: the first look found the wrong name, the next ones did not).
    static void cr_name_tick()
    {
        xr_vector<cr_name>& t = cr_names();
        for (u32 i = 0; i < t.size();)
        {
            cr_name& e = t[i];
            if (Device.dwTimeGlobal < e.due)
            {
                ++i;
                continue;
            }
            CSE_Abstract* se = Level().Server ? Level().Server->ID_to_entity(e.body) : nullptr;
            if (!se)
            {
                t.erase(t.begin() + i);
                continue;
            }
            CObject* go = Level().Objects.net_Find(e.body);
            CInventoryOwner* io = go ? smart_cast<CInventoryOwner*>(go) : nullptr;
            const xr_string want = TranslateName(e.name.c_str());
            const char* cur = io ? io->Name() : nullptr;
            const bool same = cur && (want == cur);
            if (io && !same)
            {
                Msg("* [coop-corpse2] body %u (look %u): the host showed '%s', the saved name '%s' is put back", (u32)e.body, e.stage + 1, cur ? cur : "?", want.c_str());
                io->ChangeName(e.name.c_str());
            }
            if (e.stage < 3)
            {
                static const u32 gap[3] = { 4500, 14000, 25000 };
                e.due = Device.dwTimeGlobal + gap[e.stage];
                ++e.stage;
                ++i;
            }
            else
                t.erase(t.begin() + i);
        }
    }

    // the first spawn of a player after a load: the corpses of the save come back a few seconds later
    static void cr_schedule()
    {
        if (g_cr.active || cr_held().empty())
            return;
        g_cr.active = true;
        g_cr.next = 0;
        g_cr.done = 0;
        g_cr.due = Device.dwTimeGlobal + 5000;
        Msg("* [coop-corpse2] %u corpse(s) of the save are created again in 5 s", (u32)cr_held().size());
    }

    // game thread (coop_rec_tick)
    static void cr_tick()
    {
        if (!Level().Server)
            return;
        if (g_cr.active && Device.dwTimeGlobal >= g_cr.due)
        {
            xr_vector<cr_body>& held = cr_held();
            if (g_cr.next >= held.size())
            {
                Msg("* [coop-corpse2] %u of %u corpse(s) of the save were created again", g_cr.done, (u32)held.size());
                held.clear();
                g_cr.active = false;
            }
            else
            {
                if (cr_restore_one(held[g_cr.next]))
                    ++g_cr.done;
                ++g_cr.next;
                g_cr.due = Device.dwTimeGlobal + 400;
            }
        }
        cr_trim_tick();
        cr_name_tick(); // COOP: corpse4
    }

    // ---- COOP: rec4a -- what happens when a player joins ----------------------------------------------------------------------------------
    // RespawnPlayer (the spawn after the connect and after every death) registers the player here (on_respawn). coop_rec_tick (game thread) calls pending_tick
    // every update; a few seconds later, when his body exists on the host (join_one):
    //  * a LOCKED record waits for him (he left earlier, or the world was loaded from a save): it is applied ONCE (items, money, position, body, slot) and
    //    unlocked. A record of a dead player is only unlocked ("dead, no items").
    //  * no record at all (a newcomer): he gets the start money once and his first record is made at once, so a death in the first seconds is not a new start.
    //  * a live record of this same connection (he respawned after a death): nothing, the snapshots go on.
    // The start kit is spawned by RespawnPlayer itself (coop_rec_skip_kit decides). Nothing here runs in the network thread: pending() is guarded anyway.
    struct pending_join
    {
        char nick[64];
        u32 client_id;
        u32 due;
        u32 tries;
        bool down_checked; // COOP: down6
    };
    static const u32 JOIN_DELAY_MS = 3000;
    static const u32 JOIN_TRIES = 15; // one try per second

    static xr_vector<pending_join>& pending()
    {
        static xr_vector<pending_join> p;
        return p;
    }

    static xrCriticalSection& pending_cs()
    {
        static xrCriticalSection cs;
        return cs;
    }

    // COOP: rec4a2 -- true while the join logic has not finished for this player
    static bool has_pending(const char* nick)
    {
        xrCriticalSectionGuard guard(pending_cs());
        xr_vector<pending_join>& p = pending();
        for (u32 i = 0; i < p.size(); ++i)
        {
            if (0 == _stricmp(p[i].nick, nick))
                return true;
        }
        return false;
    }

    static void on_respawn(xrClientData* cl)
    {
        if (!cl || !cl->ps)
            return;
        const char* nick = cl->ps->getName();
        if (!nick || !nick[0] || xr_strlen(nick) > 60)
            return;
        coop_time_reanchor_once(nick); // COOP: worldfix1 -- the first spawn after a coop load: the game clock goes back to the saved time (once)
        wi_schedule(cl); // COOP: worldinfo1 -- his new body gets the shared story a moment after the spawn
        cr_schedule(); // COOP: corpse2 -- the corpses of a loaded save come back after the first spawn
        xrCriticalSectionGuard guard(pending_cs());
        xr_vector<pending_join>& p = pending();
        pending_join* e = nullptr;
        for (u32 i = 0; i < p.size(); ++i)
        {
            if (0 == _stricmp(p[i].nick, nick))
            {
                e = &p[i];
                break;
            }
        }
        if (!e)
        {
            p.push_back(pending_join());
            e = &p.back();
        }
        strncpy_s(e->nick, sizeof(e->nick), nick, _TRUNCATE);
        e->client_id = cl->ID.value();
        e->due = Device.dwTimeGlobal + (u32)g_coop_join_delay; // COOP: rec4a2 (was the constant JOIN_DELAY_MS)
        e->tries = 0;
        e->down_checked = false; // COOP: down6
    }

    // COOP: seatsave1 -- find the car of the record (same id and section, else the nearest car of that section) and tell the machine of the player to sit down
    static void seat_again(u16 actor_id, const view& v, const char* nick)
    {
        const Fvector at = Fvector().set(v.car_pos[0], v.car_pos[1], v.car_pos[2]);
        CCar* car = smart_cast<CCar*>(Level().Objects.net_Find(v.car_id));
        if (car && (0 != xr_strcmp(car->cNameSect().c_str(), v.car_sec) || car->Position().distance_to(at) > 15.f))
            car = nullptr;
        if (!car)
        {
            float best = 10.f;
            for (u32 i = 0; i < Level().Objects.o_count(); ++i)
            {
                CCar* c = smart_cast<CCar*>(Level().Objects.o_get_by_iterator(i));
                if (!c || 0 != xr_strcmp(c->cNameSect().c_str(), v.car_sec))
                    continue;
                const float d = c->Position().distance_to(at);
                if (d < best) { best = d; car = c; }
            }
        }
        game_sv_freemp* fm = smart_cast<game_sv_freemp*>(Level().Server->game);
        if (!car || !fm)
        {
            Msg("* [coop-seatsave] %s: the car '%s' of his record is not here, he stays on foot", nick, v.car_sec);
            return;
        }
        NET_Packet P;
        fm->u_EventGen(P, GEG_COOP_PASSENGER, car->ID());
        P.w_u16(actor_id);
        P.w_u8(9);
        P.w_u8(v.car_seat);
        fm->u_EventSend(P);
        Msg("* [coop-seatsave] %s: asked to sit on seat %u of car %u '%s'", nick, u32(v.car_seat), u32(car->ID()), v.car_sec);
    }

    // true = finished (remove from the list), false = try again in a second
    static bool join_one(const pending_join& e, s32 start_money)
    {
        xrClientData* cl = find_player(e.nick);
        if (!cl)
        {
            Msg("* [coop-rec4a] %s is gone before his join was finished: nothing done", e.nick);
            return true;
        }
        const u32 cid = cl->ID.value();
        if (cid != e.client_id)
            return true; // he reconnected: the newer spawn made a newer entry
        CSE_ALifeCreatureActor* act = smart_cast<CSE_ALifeCreatureActor*>(cl->owner);
        const bool ready = act && act->g_Alive() && Level().Objects.net_Find(act->ID);
        if (!ready)
        {
            if (e.tries + 1 >= JOIN_TRIES)
            {
                Msg("! [coop-rec4a] %s: his body was not ready for %u s, the join logic gave up (a held record stays as it is; coop_record_apply <nick> can apply it)", e.nick, JOIN_TRIES);
                return true;
            }
            return false;
        }
        ::coop_down_restore_later(e.nick, act->ID); // COOP: down5 -- knocked down when he left (or in the save): down again
        held_rec* h = held_find(e.nick);
        if (h)
        {
            if (!h->locked && h->client_id && h->client_id != cid)
            {
                h->locked = true;
                Msg("* [coop-rec4a] %s: the held record is from an older connection: LOCKED", e.nick);
            }
            if (!h->locked)
            {
                Msg("* [coop-rec4a] %s respawned (his record is live, conn=%u): nothing to restore", e.nick, cid);
                return true;
            }
            view v;
            xr_vector<item_view> items;
            const char* err = "";
            if (!parse(h->data.data(), h->data.size(), v, items, err))
            {
                Msg("! [coop-rec4a] %s: the held record is damaged (%s): NOT applied, it stays LOCKED (coop_rec_store unlock %s makes the snapshots work again)", e.nick, err ? err : "?", e.nick);
                return true;
            }
            if (!(v.flags & F_ALIVE))
            {
                h->locked = false;
                h->client_id = cid;
                Msg("* [coop-rec4a] %s: the held record is of a dead player: nothing to restore, unlocked", e.nick);
                return true;
            }
            // COOP: rec4a2 -- he was spawned at the place of his record (assign_RP): the position part is not sent again (no second move)
            u32 coop_parts = AP_ALL;
            if (CObject* coop_ao = Level().Objects.net_Find(act->ID))
            {
                if (coop_ao->Position().distance_to(Fvector().set(v.pos[0], v.pos[1], v.pos[2])) < 2.0f)
                {
                    coop_parts &= ~(u32)AP_POS;
                    Msg("* [coop-rec4a2] %s: already at the place of his record, the move is skipped", e.nick);
                }
            }
            if (apply_record(cl, h->data.data(), h->data.size(), coop_parts))
            {
                h->locked = false;
                h->client_id = cid;
                Msg("* [coop-rec4a] %s: the held record is applied (try %u) and unlocked", e.nick, e.tries + 1);
                if (h->seat_restore && v.has_car) // COOP: seatsave1
                    seat_again(act->ID, v, e.nick);
                h->seat_restore = false;
                return true;
            }
            if (e.tries + 1 >= JOIN_TRIES)
            {
                Msg("! [coop-rec4a] %s: the record could not be applied in %u tries, it stays LOCKED (see the coop-rec2 lines above; coop_record_apply %s tries again)", e.nick, JOIN_TRIES, e.nick);
                return true;
            }
            return false;
        }
        // a newcomer: no record in the store
        if (start_money > 0)
        {
            if (game_sv_freemp* fm = smart_cast<game_sv_freemp*>(Level().Server->game))
                fm->AddMoneyToPlayer(cl->ps, start_money);
        }
        snap_scan s(-1, true);
        s(cl); // the first record of this player, made at once
        Msg("* [coop-rec4a] %s is a newcomer: start money %d, first record: new=%u failed=%u", e.nick, (int)start_money, s.created, s.failed);
        journal_maybe(false);
        return true;
    }

    static void pending_tick(s32 start_money)
    {
        // the due entries are taken out of the list first: join_one may spawn things, and a spawn of the same player may register a newer entry meanwhile
        xr_vector<pending_join> due;
        {
            xrCriticalSectionGuard guard(pending_cs());
            xr_vector<pending_join>& p = pending();
            if (p.empty())
                return;
            for (u32 i = 0; i < p.size();)
            {
                if (!p[i].down_checked) // COOP: down6 -- game thread: a player who left while down joins after 1 s
                {
                    p[i].down_checked = true;
                    if (::coop_down_waiting(p[i].nick) && p[i].due > Device.dwTimeGlobal + 1000)
                        p[i].due = Device.dwTimeGlobal + 1000;
                }
                if (Device.dwTimeGlobal >= p[i].due)
                {
                    due.push_back(p[i]);
                    p.erase(p.begin() + i);
                }
                else
                    ++i;
            }
        }
        for (u32 i = 0; i < due.size(); ++i)
        {
            pending_join& e = due[i];
            if (join_one(e, start_money))
                continue;
            e.due = Device.dwTimeGlobal + 1000;
            ++e.tries;
            xrCriticalSectionGuard guard(pending_cs());
            xr_vector<pending_join>& p = pending();
            bool newer = false; // a newer spawn of the same player made a newer entry: it wins
            for (u32 j = 0; j < p.size(); ++j)
            {
                if (0 == _stricmp(p[j].nick, e.nick))
                {
                    newer = true;
                    break;
                }
            }
            if (!newer)
                p.push_back(e);
        }
    }

    // ---- the journal of the EARLIER run: kept as _journal_prev.cpj when a server starts (a crash of the host loses the newer part of the world, so the journal is
    // NOT applied by itself: its records are newer than the last save of the world and would duplicate the loot). coop_rec_store restore <nick> takes one record from it.
    static void journal_rotate()
    {
        string_path cur, prev;
        FS.update_path(cur, "$game_saves$", "coop\\_journal.cpj");
        FS.update_path(prev, "$game_saves$", "coop\\_journal_prev.cpj");
        IReader* r = FS.r_open(cur);
        if (!r)
        {
            Msg("* [coop-rec4a] server start: there is no journal of an earlier run");
            return;
        }
        xr_vector<u8> buf;
        const u8* p = static_cast<const u8*>(r->pointer());
        buf.assign(p, p + r->length());
        FS.r_close(r);
        if (buf.size() <= 12)
        {
            Msg("* [coop-rec4a] server start: the earlier journal is empty (%u bytes), _journal_prev.cpj stays as it was", (u32)buf.size());
            return;
        }
        IWriter* w = FS.w_open(prev);
        if (!w)
        {
            Msg("! [coop-rec4a] server start: could not write savedgames\\coop\\_journal_prev.cpj");
            return;
        }
        w->w(buf.data(), (u32)buf.size());
        FS.w_close(w);
        Msg("* [coop-rec4a] server start: the journal of the earlier run (%u bytes) is kept as savedgames\\coop\\_journal_prev.cpj", (u32)buf.size());
    }

    // one record of _journal_prev.cpj (the file is checked first: hash, magic, structure)
    static bool journal_prev_get(const char* nick, xr_vector<u8>& out, char* why, size_t cap)
    {
        out.clear();
        string_path prev;
        FS.update_path(prev, "$game_saves$", "coop\\_journal_prev.cpj");
        IReader* r = FS.r_open(prev);
        if (!r)
        {
            _snprintf_s(why, cap, _TRUNCATE, "there is no savedgames\\coop\\_journal_prev.cpj (nothing was kept from an earlier run)");
            return false;
        }
        xr_vector<u8> buf;
        const u8* p = static_cast<const u8*>(r->pointer());
        buf.assign(p, p + r->length());
        FS.r_close(r);
        if (buf.size() < 12)
        {
            _snprintf_s(why, cap, _TRUNCATE, "_journal_prev.cpj is too short (%u bytes)", (u32)buf.size());
            return false;
        }
        u32 stored = 0;
        memcpy(&stored, buf.data() + buf.size() - 4, 4);
        if (stored != fnv1a(buf.data(), buf.size() - 4))
        {
            _snprintf_s(why, cap, _TRUNCATE, "_journal_prev.cpj is damaged (hash mismatch)");
            return false;
        }
        rd q(buf.data(), buf.size() - 4);
        if (q.get32() != JMAGIC)
        {
            _snprintf_s(why, cap, _TRUNCATE, "_journal_prev.cpj has a bad magic");
            return false;
        }
        const u32 count = q.get32();
        for (u32 i = 0; i < count && !q.bad; ++i)
        {
            char key[128];
            if (!q.getstr(key, sizeof(key)))
                break;
            q.get8();
            const u32 sz = q.get32();
            const u8* rec = q.take(sz);
            if (!rec)
                break;
            if (0 == _stricmp(key, nick))
            {
                char t[200];
                if (!check_text(key, rec, sz, t, sizeof(t)))
                {
                    _snprintf_s(why, cap, _TRUNCATE, "the record in _journal_prev.cpj is refused: %s", t);
                    return false;
                }
                out.assign(rec, rec + sz);
                return true;
            }
        }
        _snprintf_s(why, cap, _TRUNCATE, q.bad ? "_journal_prev.cpj is damaged (structure)" : "no record of this nick in _journal_prev.cpj");
        return false;
    }

    // a server starts: the journal of the earlier run is kept, the store and the join list are empty
    static void world_start()
    {
        wi_clear(); // COOP: worldinfo1
        cr_clear(); // COOP: corpse2
        journal_rotate();
        held().clear();
        {
            xrCriticalSectionGuard guard(pending_cs());
            pending().clear();
        }
        g_slot[0] = 0;
        Msg("* [coop-rec4a] a server starts: the store of player records is empty (a save loaded later fills it; coop_rec_store restore <nick> takes a record from the earlier journal)");
    }
    // ---- COOP: rec4a2 -- where does a returning player appear? (game_sv_freemp::assign_RP) ----------------------------------------------------
    // true = a record is held for him that join_one WILL apply (locked, or taken on an older connection) and the player in it is alive: P / yaw = his place.
    static bool spawn_place(const char* nick, u32 cid, Fvector& P, float& yaw)
    {
        if (!nick || !nick[0])
            return false;
        held_rec* h = held_find(nick);
        if (!h)
            return false;
        if (!h->locked && !(h->client_id && h->client_id != cid))
            return false; // a live record of this same connection: he respawned after a death, the normal spawn point
        view v;
        xr_vector<item_view> items;
        const char* err = "";
        if (!parse(h->data.data(), h->data.size(), v, items, err))
            return false;
        if (!(v.flags & F_ALIVE))
            return false;
        if (fabsf(v.pos[0]) + fabsf(v.pos[1]) + fabsf(v.pos[2]) < 0.01f)
            return false; // no position in the record
        P.set(v.pos[0], v.pos[1], v.pos[2]);
        yaw = v.yaw;
        return true;
    }
} // namespace coop_prec

// ---- COOP: rec3 -- entry points for the engine and for Lua (host only; on a client and in solo they do nothing) ----------------------------------
int g_coop_rec_period = 30; // COOP: rec4a (was 20) -- seconds between rounds of snapshots; inside a round ONE player per second (the gap is fixed); 0 = off. Console: coop_rec_period
int g_coop_start_money = 2500; // COOP: rec4a -- money a NEWCOMER (no record in the store) gets once; 0 = none. Console: coop_start_money
int g_coop_kit_always = 1; // COOP: rec4a -- 1 = the start kit at every respawn (development); 0 = only a player with no record gets it. Console: coop_kit_always

// called by game_sv_freemp::Update (game thread)
void coop_rec_tick()
{
    if (!coop_prec::coop_host())
        return;
    coop_prec::pending_tick((s32)g_coop_start_money); // COOP: rec4a -- players who joined a few seconds ago
    coop_prec::wi_tick(); // COOP: worldinfo1
    coop_prec::cp_tick(); // COOP: corpse1 (job queue of corpse2)
    coop_prec::cr_tick(); // COOP: corpse2
    // COOP: rec4a -- a ROUND of snapshots: one player per second (fixed gap), a new round every g_coop_rec_period seconds
    static u32 s_next = 0, s_round_start = 0, s_cursor = 0;
    if (g_coop_rec_period <= 0 || Device.dwTimeGlobal < s_next)
        return;
    if (s_cursor == 0)
        s_round_start = Device.dwTimeGlobal;
    const u32 n = coop_prec::snapshot_step(s_cursor);
    if (n == 0 || s_cursor + 1 >= n)
    {
        s_cursor = 0;
        u32 nx = s_round_start + (u32)g_coop_rec_period * 1000u;
        if (nx < Device.dwTimeGlobal + 1000)
            nx = Device.dwTimeGlobal + 1000;
        s_next = nx;
    }
    else
    {
        ++s_cursor;
        s_next = Device.dwTimeGlobal + 1000;
    }
}

// COOP: rec4a -- called by game_sv_freemp::Create when a server starts: the store and the join list start empty
void coop_rec_world_start() { coop_down_world_reset(); /* COOP: down5 */ ++g_coop_world_gen; g_coop_world_t0 = Device.dwTimeGlobal; /* COOP: stalepos1 */ coop_time_forget(); coop_prec::world_start(); } // COOP: worldfix1 (coop_time_forget)

// COOP: rec4a -- called by game_sv_freemp::RespawnPlayer for every spawn of a player (after the connect and after every death)
void coop_rec_on_respawn(xrClientData* cl)
{
    if (coop_prec::coop_host())
        coop_prec::on_respawn(cl);
}

// COOP: rec4a -- true: RespawnPlayer must NOT give the start kit to this player (coop_kit_always 0 and the store holds a record of him)
bool coop_rec_skip_kit(LPCSTR nick)
{
    if (g_coop_kit_always || !nick || !nick[0] || !coop_prec::coop_host())
        return false;
    return coop_prec::held_find(nick) != nullptr;
}
// COOP: rec4a2 -- called by game_sv_freemp::assign_RP: true = spawn this player at (P, yaw), the place in his held record
bool coop_rec_spawn_place(LPCSTR nick, u32 cid, Fvector& P, float& yaw)
{
    if (!coop_prec::coop_host())
        return false;
    return coop_prec::spawn_place(nick, cid, P, yaw);
}
bool coop_rec_is_host() { return coop_prec::coop_host(); }

// COOP: votel1 -- the vote 'load a save' succeeded: game_sv_mp::UpdateVote executed 'coop_vote_ok <slot>' on the server; the Lua side counts 5 seconds down and loads the slot
void coop_vote_ok_cmd(LPCSTR args)
{
	if (IsGameTypeSingle() || !OnServer() || !args || !args[0])
		return;
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_saves.vote_on_succeeded", coop_f))
		coop_f(args);
}

// COOP: votel1 -- how many connected clients are NOT ready yet (connecting / loading the level): the autosave waits while somebody is joining
u32 coop_clients_not_ready()
{
	if (IsGameTypeSingle() || !OnServer() || !Level().Server)
		return 0;
	struct coop_count_t
	{
		u32 n;
		void operator()(IClient* client)
		{
			xrClientData* cl = static_cast<xrClientData*>(client);
			if (cl && !cl->net_Ready)
				++n;
		}
	} coop_count{ 0 };
	Level().Server->ForEachClientDo(coop_count);
	return coop_count.n;
}

u32 coop_rec_n() { return coop_prec::coop_host() ? (u32)coop_prec::held().size() : 0; }

LPCSTR coop_rec_nick_at(u32 i)
{
    xr_vector<coop_prec::held_rec>& h = coop_prec::held();
    return (coop_prec::coop_host() && i < h.size()) ? h[i].nick : "";
}

bool coop_rec_data(LPCSTR nick, xr_vector<u8>& out)
{
    out.clear();
    if (!coop_prec::coop_host() || !nick)
        return false;
    coop_prec::held_rec* h = coop_prec::held_find(nick);
    if (!h || h->data.empty())
        return false;
    out = h->data;
    return true;
}

// refreshes every online player (called before the records are copied into a save). Returns how many records were refreshed.
u32 coop_rec_snapshot_now(bool refresh) { return coop_prec::snapshot_all(refresh); }

void coop_rec_clear_all()
{
    if (coop_prec::coop_host())
        coop_prec::held().clear();
}

// puts a record into the store (read from a save file): it is checked first (hash, format, the nick inside must be the key)
bool coop_rec_put_data(LPCSTR nick, const u8* d, size_t n, bool locked)
{
    if (!coop_prec::coop_host() || !nick || !nick[0] || xr_strlen(nick) > 60 || !d || !n)
        return false;
    char t[200];
    if (!coop_prec::check_text(nick, d, n, t, sizeof(t)))
    {
        Msg("! [coop-rec3] the record of %s was refused: %s", nick, t);
        return false;
    }
    coop_prec::held_rec* h = coop_prec::held_find(nick);
    if (!h)
    {
        coop_prec::held_rec nh;
        strncpy_s(nh.nick, sizeof(nh.nick), nick, _TRUNCATE);
        coop_prec::held().push_back(nh);
        h = coop_prec::held_find(nick);
    }
    h->data.assign(d, d + n);
    h->locked = locked;
    h->client_id = 0;
    h->seat_restore = true; // COOP: seatsave1
    return true;
}

bool coop_rec_check(LPCSTR nick, const u8* d, size_t n, char* text, size_t cap)
{
    return coop_prec::check_text(nick, d, n, text, cap);
}

void coop_rec_set_slot(LPCSTR slot) { strncpy_s(coop_prec::g_slot, sizeof(coop_prec::g_slot), slot ? slot : "", _TRUNCATE); }
LPCSTR coop_rec_get_slot() { return coop_prec::g_slot; }

// COOP: rec3 -- maintenance command coop_rec_store [list | clear | unlock <nick> | journal] (host only)
void coop_rec_store_cmd(LPCSTR args)
{
    if (!coop_prec::coop_host())
    {
        Msg("! [coop-rec3] only the coop host has a store of records");
        return;
    }
    string64 cmd, nick;
    cmd[0] = 0;
    nick[0] = 0;
    if (args)
        sscanf(args, "%63s %63s", cmd, nick);
    xr_vector<coop_prec::held_rec>& h = coop_prec::held();
    if (!cmd[0] || 0 == _stricmp(cmd, "list"))
    {
        Msg("* [coop-rec3] store: %u records, period=%d s", (u32)h.size(), g_coop_rec_period);
        for (u32 i = 0; i < h.size(); ++i)
        {
            char t[200];
            coop_prec::check_text(h[i].nick, h[i].data.data(), h[i].data.size(), t, sizeof(t));
            Msg("*   %s: %s, %s, conn=%u", h[i].nick, h[i].locked ? "LOCKED" : "live", t, h[i].client_id);
        }
    }
    else if (0 == _stricmp(cmd, "clear"))
    {
        h.clear();
        Msg("* [coop-rec3] the store is empty now");
    }
    else if (0 == _stricmp(cmd, "unlock"))
    {
        coop_prec::held_rec* r = nick[0] ? coop_prec::held_find(nick) : nullptr;
        if (!r)
        {
            Msg("! [coop-rec3] no record for '%s' (usage: coop_rec_store unlock <nick>)", nick);
            return;
        }
        r->locked = false;
        r->client_id = 0;
        Msg("* [coop-rec3] %s: unlocked, the next snapshot will overwrite the record", r->nick);
    }
    else if (0 == _stricmp(cmd, "journal"))
    {
        const bool wrote = coop_prec::journal_write();
        char t[300];
        const bool ok = coop_prec::journal_check(t, sizeof(t));
        Msg("* [coop-rec3] journal: written=%d, read back: %s (%s)", wrote ? 1 : 0, ok ? "OK" : "PROBLEM", t);
    }
    else if (0 == _stricmp(cmd, "restore"))
    {
        if (!nick[0])
        {
            Msg("! [coop-rec4a] usage: coop_rec_store restore <nick>   (takes his record from the journal of the earlier run, savedgames\\coop\\_journal_prev.cpj)");
            return;
        }
        xr_vector<u8> jd;
        char why[200];
        if (!coop_prec::journal_prev_get(nick, jd, why, sizeof(why)))
        {
            Msg("! [coop-rec4a] %s: %s", nick, why);
            return;
        }
        if (coop_rec_put_data(nick, jd.data(), jd.size(), true))
            Msg("* [coop-rec4a] %s: the record of the earlier journal is in the store (LOCKED, %u bytes): it is applied when he joins (a player who is online already: coop_record_apply)", nick, (u32)jd.size());
    }
    else
        Msg("! [coop-rec3] usage: coop_rec_store [list | clear | unlock <nick> | journal | restore <nick>]");
}

// COOP: worldinfo1 -- called by CInventoryOwner::OnReceiveInfo / OnDisableInfo on EVERY machine: only the host, only for players (CActor)
void coop_world_info_changed(const CInventoryOwner* who, shared_str info, bool added)
{
    if (coop_prec::g_wi_busy || !who || !info.size())
        return;
    if (!g_pGameLevel || !Level().Server || !coop_prec::coop_host())
        return;
    const CActor* a = smart_cast<const CActor*>(who);
    if (!a)
        return;
    coop_prec::wi_changed(a, info, added);
}

// the shared story as text (names joined by new-line characters): saved with the world by coop_saves.script
LPCSTR coop_world_infos_text()
{
    static xr_string s;
    s.clear();
    if (!g_pGameLevel || !Level().Server || !coop_prec::coop_host())
        return "";
    xr_vector<shared_str>& v = coop_prec::world_infos();
    for (u32 i = 0; i < v.size(); ++i)
    {
        if (i)
            s += '\n';
        s += v[i].c_str();
    }
    return s.c_str();
}

// a world was loaded: the set of the save replaces the (empty) set of the new server
void coop_world_infos_put(LPCSTR text)
{
    if (!text || !g_pGameLevel || !Level().Server || !coop_prec::coop_host())
        return;
    xr_vector<shared_str>& v = coop_prec::world_infos();
    v.clear();
    xr_string cur;
    for (const char* p = text;; ++p)
    {
        if (*p == '\n' || *p == 0)
        {
            if (!cur.empty() && !coop_prec::wi_personal(shared_str(cur.c_str()))) // COOP: sleep2
                v.push_back(shared_str(cur.c_str()));
            cur.clear();
            if (*p == 0)
                break;
        }
        else
            cur += *p;
    }
    coop_prec::g_wi_mirrored = false; // COOP: npcfix3 -- the A-Life does not exist yet while a save is read: coop_world_infos_mirror_tick() copies the story into entity 0 once it is ready
    Msg("* [coop-worldinfo] %u info portion(s) of the shared story were loaded from the save", (u32)v.size());
}

// COOP: npcfix3 -- server tick (host): copies the shared story into the info registry of the A-Life hero (entity 0, read by has_alife_info() of Cord's logic) ONCE after a load / new
// game, as soon as the A-Life is ready. coop_world_infos_put() runs while the save is read, before the A-Life exists, and an info the body already knows never reaches wi_changed again.
void coop_world_infos_mirror_tick()
{
    if (coop_prec::g_wi_mirrored)
        return;
    if (!ai().get_alife() || !ai().alife().initialized())
        return;
    coop_prec::g_wi_mirrored = true;
    xr_vector<shared_str>& v = coop_prec::world_infos();
    for (u32 i = 0; i < v.size(); ++i)
        coop_alife_story_info(v[i].c_str(), true);
    if (!v.empty())
        Msg("* [coop-worldinfo] %u info portion(s) of the shared story were put into the A-Life hero (entity 0)", (u32)v.size());
}

// COOP: corpse2 -- the corpses of the world as ONE binary string for the save (host only); false = none
bool coop_corpses_get_data(xr_vector<u8>& out)
{
    out.clear();
    if (!g_pGameLevel || !Level().Server || !coop_prec::coop_host())
        return false;
    u32 items = 0, bad = 0;
    const u32 n = coop_prec::cr_collect(out, items, bad);
    Msg("* [coop-corpse2] save: %u corpse(s), %u item(s), %u bytes, %u problem(s)", n, items, (u32)out.size(), bad);
    if (n == 0)
    {
        out.clear();
        return false;
    }
    return true;
}

// COOP: corpse2 -- a save was loaded: its corpses wait until the first player spawns (an empty string = none)
void coop_corpses_put_data(const u8* d, size_t n)
{
    if (!g_pGameLevel || !Level().Server || !coop_prec::coop_host())
        return;
    coop_prec::cr_clear();
    if (!d || n == 0)
        return;
    xr_vector<coop_prec::cr_body> v;
    const char* err = nullptr;
    if (!coop_prec::cr_parse(d, n, v, err))
    {
        Msg("! [coop-corpse2] the corpses of the save are refused: %s (none will be created)", err ? err : "?");
        return;
    }
    u32 items = 0;
    for (size_t i = 0; i < v.size(); ++i)
        items += (u32)v[i].items.size();
    coop_prec::cr_held() = v;
    Msg("* [coop-corpse2] %u corpse(s) with %u item(s) were loaded from the save (%u bytes)", (u32)v.size(), items, (u32)n);
}
