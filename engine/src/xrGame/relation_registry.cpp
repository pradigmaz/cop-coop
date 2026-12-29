//////////////////////////////////////////////////////////////////////////
// relation_registry.cpp:	реестр для хранения данных об отношении персонажа к 
//							другим персонажам
//////////////////////////////////////////////////////////////////////////

#include "StdAfx.h"
#include <atomic> // COOP: regfix1-inc
#include "relation_registry.h"
#include "alife_registry_wrappers.h"
#include "xrServer.h" // COOP: npcfix2 (ForceSetGoodwill finds a player body through the server)
#include "Level.h" // COOP: savka1 (the live game objects of the two characters)
#include "InventoryOwner.h" // COOP: savka1

#include "character_community.h"
#include "character_reputation.h"
#include "character_rank.h"

#include "alife_graph_registry.h"
#include "alife_object_registry.h"
#include "InfoPortionDefs.h"
#include "xrServer_Objects_ALife_Monsters.h"
#include "../xrScripts/script_engine.h"


//////////////////////////////////////////////////////////////////////////

SRelation::SRelation()
{
	m_iGoodwill = NEUTRAL_GOODWILL;
}

SRelation::~SRelation()
{
}

//////////////////////////////////////////////////////////////////////////

void RELATION_DATA::clear	()
{
	personal.clear();
	communities.clear();
}

void RELATION_DATA::load (IReader& stream)
{
	load_data(personal, stream);
	load_data(communities, stream);
}

void RELATION_DATA::save (IWriter& stream)
{
	save_data(personal, stream);
	save_data(communities, stream);
}

//////////////////////////////////////////////////////////////////////////

RELATION_REGISTRY::RELATION_MAP_SPOTS::RELATION_MAP_SPOTS()
{
	spot_names[ALife::eRelationTypeFriend]		= "friend_location";
	spot_names[ALife::eRelationTypeNeutral]		= "neutral_location";
	spot_names[ALife::eRelationTypeEnemy]		= "enemy_location";
	spot_names[ALife::eRelationTypeWorstEnemy]	= "enemy_location";
	spot_names[ALife::eRelationTypeLast]		= "neutral_location";
}
//////////////////////////////////////////////////////////////////////////

CRelationRegistryWrapper*					RELATION_REGISTRY::m_relation_registry	= nullptr;
RELATION_REGISTRY::FIGHT_VECTOR*			RELATION_REGISTRY::m_fight_registry		= nullptr;
RELATION_REGISTRY::RELATION_MAP_SPOTS*		RELATION_REGISTRY::m_spot_names			= nullptr;


//////////////////////////////////////////////////////////////////////////


RELATION_REGISTRY::RELATION_REGISTRY  ()
{
}

RELATION_REGISTRY::~RELATION_REGISTRY ()
{
}

//////////////////////////////////////////////////////////////////////////

extern void load_attack_goodwill();
extern bool IsGameTypeSingle	();
// COOP: regfix1-def -- one lock for the local (no A-Life) registries of a client, see alife_registry_wrapper.h
xrCriticalSection& CoopLocalRegistryLock()
{
	static xrCriticalSection coop_lock;
	return coop_lock;
}

CRelationRegistryWrapper& RELATION_REGISTRY::relation_registry()
{
	if(!m_relation_registry){
		// COOP: regfix1-init -- two threads (HUD of the main thread and CActor::shedule_Update) may come here at the first frame: create under the lock and publish the finished object
		xrCriticalSectionGuard coop_guard(&CoopLocalRegistryLock());
		if(!m_relation_registry){
			CRelationRegistryWrapper* coop_new = new CRelationRegistryWrapper();
			load_attack_goodwill();
			std::atomic_thread_fence(std::memory_order_release);
			m_relation_registry = coop_new;
		}
	}

	return *m_relation_registry;
}


RELATION_REGISTRY::FIGHT_VECTOR& RELATION_REGISTRY::fight_registry()
{
	if(!m_fight_registry)
		m_fight_registry = new FIGHT_VECTOR();

	return *m_fight_registry;
}

void RELATION_REGISTRY::clear_relation_registry()
{
	xr_delete(m_relation_registry);
	xr_delete(m_fight_registry);
	xr_delete(m_spot_names);
}

const shared_str& RELATION_REGISTRY::GetSpotName(ALife::ERelationType& type)
{
	if(!m_spot_names)
		m_spot_names = new RELATION_MAP_SPOTS();
	return m_spot_names->GetSpotName(type);
}

//////////////////////////////////////////////////////////////////////////

void RELATION_REGISTRY::ClearRelations	(u16 person_id)
{
	const RELATION_DATA* relation_data = relation_registry().registry().objects_ptr(person_id);
	if(relation_data)
	{
		relation_registry().registry().objects(person_id).clear();
	}
}



//////////////////////////////////////////////////////////////////////////
CHARACTER_GOODWILL	 RELATION_REGISTRY::GetGoodwill			(u16 from, u16 to) const 
{
	const RELATION_DATA* relation_data = relation_registry().registry().objects_ptr(from);

	if(relation_data)
	{
		PERSONAL_RELATION_MAP::const_iterator it = relation_data->personal.find(to);
		if(relation_data->personal.end() != it)
		{
			const SRelation& relation = (*it).second;
			return relation.Goodwill();
		}
	}
	//если отношение еще не задано, то возвращаем нейтральное
	return NEUTRAL_GOODWILL;
}

void RELATION_REGISTRY::SetGoodwill 	(u16 from, u16 to, CHARACTER_GOODWILL goodwill)
{
	RELATION_DATA& relation_data = relation_registry().registry().objects(from);

	static Ivector2 gw_limits		= pSettings->r_ivector2(ACTIONS_POINTS_SECT, "personal_goodwill_limits");
	clamp							(goodwill, gw_limits.x, gw_limits.y);

	relation_data.personal[to].SetGoodwill(goodwill);
}

void RELATION_REGISTRY::ForceSetGoodwill 	(u16 from, u16 to, CHARACTER_GOODWILL goodwill)
{
	RELATION_DATA& relation_data = relation_registry().registry().objects(from);

	// COOP: talk21 -- a pure client has no A-Life (Lua force_set_goodwill was a native crash there): the communities come from the live objects
	if (!IsGameTypeSingle() && !ai().get_alife())
	{
		CInventoryOwner* cl_from = g_pGameLevel ? smart_cast<CInventoryOwner*>(Level().Objects.net_Find(from)) : nullptr;
		CInventoryOwner* cl_to = g_pGameLevel ? smart_cast<CInventoryOwner*>(Level().Objects.net_Find(to)) : nullptr;
		if (cl_from && cl_to)
			relation_data.personal[to].SetGoodwill(goodwill - GetCommunityGoodwill(cl_from->Community(), to) - GetObjectCommunityRelation(from, cl_from->Community(), to, cl_to->Community()));
		return;
	}

	CSE_ALifeTraderAbstract* from_obj	= smart_cast<CSE_ALifeTraderAbstract*>(ai().alife().objects().object(from));
	CSE_ALifeTraderAbstract* to_obj		= smart_cast<CSE_ALifeTraderAbstract*>(ai().alife().objects().object(to));
	// COOP: npcfix2 -- a player body is a server entity (xrServer) but not an A-Life object, so the goodwill NPC -> player was never set ("cannot convert obj to CSE_ALifeTraderAbstract").
	if (!IsGameTypeSingle())
	{
		if (!from_obj)
			from_obj = smart_cast<CSE_ALifeTraderAbstract*>(ai().alife().server().ID_to_entity(from));
		if (!to_obj)
			to_obj = smart_cast<CSE_ALifeTraderAbstract*>(ai().alife().server().ID_to_entity(to));
	}
	
	if (!from_obj||!to_obj){
		ai().script_engine().script_log		(ScriptStorage::eLuaMessageTypeError,"RELATION_REGISTRY::ForceSetGoodwill  : cannot convert obj to CSE_ALifeTraderAbstract!");
		return;
	}	
	// COOP: savka1 -- the personal goodwill is stored as (the wanted value - what the communities add), so it must be made with the SAME communities the attitude is computed with later:
	// those of the live game objects. A player body is a server entity whose community may differ from the one of the live actor (the live one comes from the team of the player). Cause (savka1):
	// for a bandit told "neutral to the player" the stored value was then off by +5000, and Savka showed as a friend to the host.
	CHARACTER_COMMUNITY_INDEX coop_from_comm = from_obj->Community();
	CHARACTER_COMMUNITY_INDEX coop_to_comm = to_obj->Community();
	if (!IsGameTypeSingle() && g_pGameLevel)
	{
		CInventoryOwner* coop_io_from = smart_cast<CInventoryOwner*>(Level().Objects.net_Find(from));
		CInventoryOwner* coop_io_to = smart_cast<CInventoryOwner*>(Level().Objects.net_Find(to));
		if (coop_io_from) coop_from_comm = coop_io_from->Community();
		if (coop_io_to) coop_to_comm = coop_io_to->Community();
	}
	CHARACTER_GOODWILL community_to_obj_goodwill		= GetCommunityGoodwill	(coop_from_comm, to					);
	CHARACTER_GOODWILL community_to_community_goodwill	= GetObjectCommunityRelation(
		from, coop_from_comm, to, coop_to_comm);
	
	relation_data.personal[to].SetGoodwill(goodwill - community_to_obj_goodwill - community_to_community_goodwill);
}


void RELATION_REGISTRY::ChangeGoodwill 	(u16 from, u16 to, CHARACTER_GOODWILL delta_goodwill)
{
	CHARACTER_GOODWILL new_goodwill		= GetGoodwill(from, to)+ delta_goodwill;
	SetGoodwill							(from, to, new_goodwill);
}

//////////////////////////////////////////////////////////////////////////
CHARACTER_GOODWILL	 RELATION_REGISTRY::GetCommunityGoodwill (CHARACTER_COMMUNITY_INDEX from_community, u16 to_character) const 
{
	const RELATION_DATA* relation_data = relation_registry().registry().objects_ptr(to_character);

	if(relation_data)
	{
		COMMUNITY_RELATION_MAP::const_iterator it = relation_data->communities.find(from_community);
		if(relation_data->communities.end() != it)
		{
			const SRelation& relation = (*it).second;
			return relation.Goodwill();
		}
	}
	//если отношение еще не задано, то возвращаем нейтральное
	return NEUTRAL_GOODWILL;
}

void RELATION_REGISTRY::SetCommunityGoodwill 	(CHARACTER_COMMUNITY_INDEX from_community, u16 to_character, CHARACTER_GOODWILL goodwill)
{
	static Ivector2 gw_limits		= pSettings->r_ivector2(ACTIONS_POINTS_SECT, "community_goodwill_limits");
	clamp							(goodwill, gw_limits.x, gw_limits.y);
	RELATION_DATA& relation_data	= relation_registry().registry().objects(to_character);

	relation_data.communities[from_community].SetGoodwill(goodwill);
}

void RELATION_REGISTRY::ChangeCommunityGoodwill (CHARACTER_COMMUNITY_INDEX from_community, u16 to_character, CHARACTER_GOODWILL delta_goodwill)
{
	CHARACTER_GOODWILL gw = GetCommunityGoodwill(from_community, to_character)+ delta_goodwill;
	SetCommunityGoodwill	(from_community, to_character, gw);
}
//////////////////////////////////////////////////////////////////////////

CHARACTER_GOODWILL	 RELATION_REGISTRY::GetCommunityRelation		(CHARACTER_COMMUNITY_INDEX index1, CHARACTER_COMMUNITY_INDEX index2) const
{
	return CHARACTER_COMMUNITY::relation(index1, index2);
}

// COP_ENGINE_PATCH: COP-ENG-278
CHARACTER_GOODWILL RELATION_REGISTRY::GetObjectCommunityRelation(u16 from, CHARACTER_COMMUNITY_INDEX from_community,
	u16 to, CHARACTER_COMMUNITY_INDEX to_community) const
{
	const auto goodwill = GetCommunityRelation(from_community, to_community);
	if (goodwill >= NEUTRAL_GOODWILL)
		return goodwill;

	const auto* simulator = ai().get_alife();
	const auto* actor = simulator ? simulator->graph().actor() : nullptr;
	if (!actor || (from != actor->ID && to != actor->ID))
		return goodwill;

	const auto other_community = from == actor->ID ? to_community : from_community;
	const auto community_id = CHARACTER_COMMUNITY::IndexToId(other_community);
	if (xr_strcmp(*community_id, "monolith") != 0)
		return goodwill;

	const auto* known_info = simulator->registry().get<CInfoPortionRegistry>().object(actor->ID, true);
	static const shared_str achievement("pf_story_path_continues_achievement_gained");
	if (known_info && std::any_of(known_info->begin(), known_info->end(), CFindByIDPred(achievement)))
		return NEUTRAL_GOODWILL;

	return goodwill;
}

CHARACTER_GOODWILL	 RELATION_REGISTRY::GetRankRelation				(CHARACTER_RANK_VALUE rank1, CHARACTER_RANK_VALUE rank2) const
{
	CHARACTER_RANK rank_from, rank_to;
	rank_from.set(rank1);
	rank_to.set(rank2);
	return CHARACTER_RANK::relation(rank_from.index(), rank_to.index());
}

CHARACTER_GOODWILL	 RELATION_REGISTRY::GetReputationRelation		(CHARACTER_REPUTATION_VALUE rep1, CHARACTER_REPUTATION_VALUE rep2) const
{
	CHARACTER_REPUTATION rep_from, rep_to;
	rep_from.set(rep1);
	rep_to.set(rep2);
	return CHARACTER_REPUTATION::relation(rep_from.index(), rep_to.index());
}

//////////////////////////////////////////////////////////////////////////

void RELATION_REGISTRY::SetCommunityRelation( CHARACTER_COMMUNITY_INDEX index1, CHARACTER_COMMUNITY_INDEX index2, CHARACTER_GOODWILL goodwill )
{
	CHARACTER_COMMUNITY::set_relation( index1, index2, goodwill );
}
