#include "stdafx.h"
#include "game_cl_freemp.h"
#include "clsid_game.h"
#include "../../xrEngine/xr_level_controller.h"
#include "UIGameFreeMP.h"
#include "actor_mp_client.h"
#include "game_sv_freemp.h"
#include "../../xrEngine/IGame_Persistent.h" // COOP
#include "ui/UIActorMenu.h"
#include "ui/UIMainIngameWnd.h"
#include "ai_space.h" // COOP
#include "alife_simulator.h" // COOP
#include "Car.h" // COOP: forwarded door commands
#include "Actor.h" // COOP
#include "alife_time_manager.h" // COOP

game_cl_freemp::game_cl_freemp()
{
	if (!g_dedicated_server)
	{
		m_pVoiceChat = new CVoiceChat();
	}
}

game_cl_freemp::~game_cl_freemp()
{
	xr_delete(m_pVoiceChat);
}

CUIGameCustom* game_cl_freemp::createGameUI()
{
	if (g_dedicated_server)
		return nullptr;

	CLASS_ID clsid = CLSID_GAME_UI_FREEMP;
	m_game_ui = smart_cast<CUIGameFMP*> (NEW_INSTANCE(clsid));
	R_ASSERT(m_game_ui);
	m_game_ui->Load();
	m_game_ui->SetClGame(this);

	return m_game_ui;
}

void game_cl_freemp::SetGameUI(CUIGameCustom* uigame)
{
	inherited::SetGameUI(uigame);
	m_game_ui = smart_cast<CUIGameFMP*>(uigame);
	R_ASSERT(m_game_ui);

	if (m_pVoiceChat)
	{
		m_game_ui->UIMainIngameWnd->SetVoiceDistance(m_pVoiceChat->GetDistance());
	}
}

void game_cl_freemp::OnConnected()
{
	inherited::OnConnected();

	if (m_game_ui)
	{
		R_ASSERT(!g_dedicated_server);
		m_game_ui = smart_cast<CUIGameFMP*>	(CurrentGameUI());
		m_game_ui->SetClGame(this);
	}

	luabind::functor<void>	funct;
	R_ASSERT(ai().script_engine().functor("mp_game_cl.on_connected", funct));
	funct();
}

void game_cl_freemp::net_import_state(NET_Packet& P)
{
	inherited::net_import_state(P);
}

void game_cl_freemp::net_import_update(NET_Packet& P)
{
	inherited::net_import_update(P);
}

void game_cl_freemp::shedule_Update(u32 dt)
{
	game_cl_GameState::shedule_Update(dt);

	if (!local_player)
		return;

	if (!g_dedicated_server && m_pVoiceChat)
	{
		const bool started = m_pVoiceChat->IsStarted();
		const bool is_dead = !local_player || local_player->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD);
		const bool has_shown_dialogs = CurrentGameUI()->HasShownDialogs();
		if (started && (is_dead || has_shown_dialogs))
		{
			m_pVoiceChat->Stop();
			CurrentGameUI()->UIMainIngameWnd->SetActiveVoiceIcon(false);
		}
		m_pVoiceChat->Update();
	}

	for (auto cl : players)
	{
		game_PlayerState* ps = cl.second;
		if (!ps || ps->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD)) continue;

		CActor* pActor = smart_cast<CActor*>(Level().Objects.net_Find(ps->GameID));
		if (!pActor || !pActor->g_Alive()) continue;

		pActor->SetName(ps->getName());
		pActor->cName_set(ps->getName());

		if (ps->team != pActor->Community())
		{
			CHARACTER_COMMUNITY	community;
			community.set(ps->team);
			pActor->SetCommunity(community.index());
			pActor->ChangeTeam(community.team(), 0, 0);
		}

		if (local_player->GameID == ps->GameID)
		{
			pActor->set_money((u32)ps->money_for_round, false);
		}
	}
}

// COOP: defined in level_script.cpp (calls coop_net.on_message of the Lua scripts)
void coop_deliver_lua_message(LPCSTR msg);

// COOP: find a keyframe by weather cycle name and keyframe time ("20:00:00")
static CEnvDescriptor* coop_find_env_desc(CEnvironment& env, const shared_str& weather, const shared_str& ident)
{
	auto it = env.WeatherCycles.find(weather);
	if (it == env.WeatherCycles.end())
		return nullptr;
	for (CEnvDescriptor* d : it->second)
		if (d->m_identifier == ident)
			return d;
	return nullptr;
}

// COOP: make the client blend the same pair of keyframes as the host. Textures of the keyframes that leave the pair are
// released, textures of the new ones are created only if they were not already in use (same handling as SelectEnvs).
static void coop_apply_env_pair(CEnvironment& env, const shared_str& w0, const shared_str& i0, const shared_str& w1, const shared_str& i1)
{
	CEnvDescriptor* d0 = coop_find_env_desc(env, w0, i0);
	CEnvDescriptor* d1 = coop_find_env_desc(env, w1, i1);
	if (!d0 || !d1)
	{
		Msg("! [coop-wpair] keyframe not found: %s/%s %s/%s", w0.c_str(), i0.c_str(), w1.c_str(), i1.c_str());
		return;
	}
	CEnvDescriptor* o0 = env.Current[0];
	CEnvDescriptor* o1 = env.Current[1];
	if (o0 == d0 && o1 == d1)
		return;
	if (o0 && o0 != d0 && o0 != d1)
		o0->on_device_destroy();
	if (o1 && o1 != o0 && o1 != d0 && o1 != d1)
		o1->on_device_destroy();
	env.Current[0] = d0;
	env.Current[1] = d1;
	if (d0 != o0 && d0 != o1)
		d0->on_device_create();
	if (d1 != d0 && d1 != o0 && d1 != o1)
		d1->on_device_create();
}

void game_cl_freemp::TranslateGameMessage(u32 msg, NET_Packet& P)
{
	switch (msg)
	{
	case GAME_EVENT_MP_REPAIR_SUCCESS:
	{
		if (m_game_ui && m_game_ui->ActorMenu().IsShown() && m_game_ui->ActorMenu().GetMenuMode() == mmUpgrade)
		{
			u16 itemId = P.r_u16();
			PIItem item = smart_cast<PIItem>(Level().Objects.net_Find(itemId));
			if (item)
			{
				m_game_ui->ActorMenu().OnSuccessRepairMP(item);
			}
		}
	}break;
	case game_sv_freemp::COOP_GAME_EVENT_WEATHER: // COOP: the host changed the weather
	{
		shared_str coop_name;
		P.r_stringZ(coop_name);
		const bool coop_forced = P.r_u8() != 0;
		// COOP: the pair of keyframes the host blends now (cycle name + keyframe time for both)
		shared_str coop_w0, coop_i0, coop_w1, coop_i1;
		const bool coop_has_pair = P.r_u8() != 0;
		if (coop_has_pair)
		{
			P.r_stringZ(coop_w0);
			P.r_stringZ(coop_i0);
			P.r_stringZ(coop_w1);
			P.r_stringZ(coop_i1);
		}
		if (!OnServer() && coop_name.size() && g_pGamePersistent)
		{
			// the first message after joining is applied at once, later ones as the host asked (smooth or forced)
			const bool coop_now = coop_forced || !m_coop_weather_received;
			CEnvironment& coop_env = g_pGamePersistent->Environment();
			coop_env.SetWeather(coop_name, coop_now);
			m_coop_weather_received = true;
			if (coop_has_pair && !coop_env.bWFX)
				coop_apply_env_pair(coop_env, coop_w0, coop_i0, coop_w1, coop_i1);
		}
	}break;
	case game_sv_freemp::COOP_GAME_EVENT_CAR_DOOR_FWD: // COOP: the host forwards a door command to the driver of a car
	{
		const u16 coop_fa = P.r_u16();
		const u16 coop_fc = P.r_u16();
		const u16 coop_fb = P.r_u16();
		const u8 coop_fcmd = P.r_u8();
		if (!OnServer() && Actor() && Actor()->ID() == coop_fa)
			if (CCar* coop_fcar = smart_cast<CCar*>(Level().Objects.net_Find(coop_fc)))
				coop_fcar->CoopDoorCmd(coop_fb, coop_fcmd, true);
	}break;
	case game_sv_freemp::COOP_GAME_EVENT_LUA: // COOP: a text message of the host's Lua
	{
		xr_string coop_msg;
		P.r_stringZ(coop_msg);
		if (!OnServer())
			coop_deliver_lua_message(coop_msg.c_str());
	}break;
	case game_sv_freemp::COOP_GAME_EVENT_WFX: // COOP: the host started/stopped a weather effect (surge)
	{
		const u8 coop_action = P.r_u8();
		shared_str coop_name;
		P.r_stringZ(coop_name);
		const float coop_time = P.r_float();
		if (!OnServer() && g_pGamePersistent)
		{
			CEnvironment& coop_env = g_pGamePersistent->Environment();
			if (coop_env.Current[0] && coop_env.Current[1])
			{
				if (coop_action == 2)
				{
					if (coop_env.IsWFXPlaying()) coop_env.StopWFX();
				}
				else if (coop_name.size() && !coop_env.IsWFXPlaying())
				{
					if (coop_action == 0) coop_env.SetWeatherFX(coop_name);
					else coop_env.StartWeatherFXFromTime(coop_name, coop_time);
				}
			}
		}
	}break;
	default:
		inherited::TranslateGameMessage(msg, P);
	};
}

// COOP: votel1 -- client side of the vote 'load a save'. The packet of the start: command string, name of the player who started it, time to decide (ms).
void game_cl_freemp::OnVoteStart(NET_Packet& P)
{
	inherited::OnVoteStart(P);
	string1024 coop_cmd = "";
	string256 coop_starter = "";
	P.r_stringZ(coop_cmd);
	P.r_stringZ(coop_starter);
	const u32 coop_ms = P.r_u32();
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_saves.vote_on_start", coop_f))
		coop_f(static_cast<LPCSTR>(coop_cmd), static_cast<LPCSTR>(coop_starter), static_cast<int>(coop_ms));
}
void game_cl_freemp::OnVoteStop(NET_Packet& P)
{
	inherited::OnVoteStop(P);
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_saves.vote_on_stop", coop_f))
		coop_f();
}
void game_cl_freemp::OnVoteEnd(NET_Packet& P)
{
	inherited::OnVoteEnd(P);
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_saves.vote_on_end", coop_f))
		coop_f();
}

bool game_cl_freemp::OnKeyboardPress(int key)
{
	switch (key)
	{
	// COOP: voting is disabled on the server; swallow its keys so no 'voting unavailable' message is shown
	case kVOTE_BEGIN:
	case kVOTE:
	case kVOTEYES:
	case kVOTENO:
		return true;
	case kVOICE_CHAT:
	{
		if (local_player && !local_player->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD))
		{
			if (!m_pVoiceChat->IsStarted())
			{
				m_pVoiceChat->Start();
				CurrentGameUI()->UIMainIngameWnd->SetActiveVoiceIcon(true);
			}
		}
		return true;
	}break;

	case kVOICE_DISTANCE:
	{
		if (local_player && !local_player->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD))
		{
			u8 distance = m_pVoiceChat->SwitchDistance();
			CurrentGameUI()->UIMainIngameWnd->SetVoiceDistance(distance);
		}
		return true;
	}break;
	case kJUMP:
	{
		bool b_need_to_send_ready = false;

		CObject* curr = Level().CurrentControlEntity();
		if (!curr) return(false);

		bool is_actor = !!smart_cast<CActor*>(curr);
		bool is_spectator = !!smart_cast<CSpectator*>(curr);

		game_PlayerState* ps = local_player;

		if (is_spectator || (is_actor && ps && ps->testFlag(GAME_PLAYER_FLAG_VERY_VERY_DEAD)))
		{
			b_need_to_send_ready = true;
		}

		if (b_need_to_send_ready)
		{
			CGameObject* GO = smart_cast<CGameObject*>(curr);
			NET_Packet			P;
			GO->u_EventGen(P, GE_GAME_EVENT, GO->ID());
			P.w_u16(GAME_EVENT_PLAYER_READY);
			GO->u_EventSend(P);
			return				true;
		}
		else
		{
			return false;
		}
	}
	}

	return inherited::OnKeyboardPress(key);
}

bool game_cl_freemp::OnKeyboardRelease(int key)
{
	switch (key)
	{
	case kVOICE_CHAT:
	{
		m_pVoiceChat->Stop();
		CurrentGameUI()->UIMainIngameWnd->SetActiveVoiceIcon(false);
		return true;
	}break;

	default:
		break;
	}

	return inherited::OnKeyboardRelease(key);
}
LPCSTR game_cl_freemp::GetGameScore(string32& score_dest)
{
	s32 frags = local_player ? local_player->frags() : 0;
	xr_sprintf(score_dest, "[%d]", frags);
	return score_dest;
}

// COOP: nicktags1. Nicks above the heads of the other players (function in Actor.cpp).
void coop_render_nametags();
void coop_render_down(); // COOP: down1

void game_cl_freemp::OnRender()
{
	inherited::OnRender();

	coop_render_nametags(); // COOP: nicktags1
	coop_render_down(); // COOP: down1

	if (m_pVoiceChat)
		m_pVoiceChat->OnRender();
}

void game_cl_freemp::OnVoiceMessage(NET_Packet* P)
{
	m_pVoiceChat->ReceiveMessage(P);
}

bool IsGameTypeSingleCompatible()
{
	return IsGameTypeSingle() || (g_pGamePersistent->GameType() == eGameIDFreeMP);
}

// COOP: host: the clock is the A-Life clock (as game_cl_Single); remote client: the clock received from the host
static inline bool coop_cl_alife_clock() { return ai().get_alife() && ai().alife().initialized(); }

ALife::_TIME_ID game_cl_freemp::GetStartGameTime()
{
	return coop_cl_alife_clock() ? ai().alife().time_manager().start_game_time() : inherited::GetStartGameTime();
}

ALife::_TIME_ID game_cl_freemp::GetGameTime()
{
	return coop_cl_alife_clock() ? ai().alife().time_manager().game_time() : inherited::GetGameTime();
}

float game_cl_freemp::GetGameTimeFactor()
{
	return coop_cl_alife_clock() ? ai().alife().time_manager().time_factor() : inherited::GetGameTimeFactor();
}

void game_cl_freemp::SetGameTimeFactor(const float fTimeFactor)
{
	if (OnServer() && Level().Server && Level().Server->game)
		Level().Server->game->SetGameTimeFactor(fTimeFactor);
	else
		inherited::SetGameTimeFactor(fTimeFactor);
}

ALife::_TIME_ID game_cl_freemp::GetEnvironmentGameTime()
{
	return coop_cl_alife_clock() ? ai().alife().time_manager().game_time() : inherited::GetEnvironmentGameTime();
}

float game_cl_freemp::GetEnvironmentGameTimeFactor()
{
	return coop_cl_alife_clock() ? ai().alife().time_manager().time_factor() : inherited::GetEnvironmentGameTimeFactor();
}

void game_cl_freemp::SetEnvironmentGameTimeFactor(const float fTimeFactor)
{
	if (OnServer() && Level().Server && Level().Server->game)
		Level().Server->game->SetGameTimeFactor(fTimeFactor);
	else
		inherited::SetEnvironmentGameTimeFactor(fTimeFactor);
}
