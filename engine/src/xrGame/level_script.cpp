////////////////////////////////////////////////////////////////////////////
//	Module 		: level_script.cpp
//	Created 	: 28.06.2004
//  Modified 	: 28.06.2004
//	Author		: Dmitriy Iassenev
//	Description : Level script export
////////////////////////////////////////////////////////////////////////////

#include "StdAfx.h"
#include "pch_script.h"

// COP_ENGINE_PATCH: COP-ENG-243 - stable through Lua/save reloads, new on process restart.
static LPCSTR game_application_session()
{
    static const xr_string session = []()
    {
        FILETIME created = {}, exited = {}, kernel = {}, user = {};
        GetProcessTimes(GetCurrentProcess(), &created, &exited, &kernel, &user);
        string64 value;
        xr_sprintf(value, "%lu:%08lx%08lx", GetCurrentProcessId(), created.dwHighDateTime, created.dwLowDateTime);
        return xr_string(value);
    }();
    return session.c_str();
}
#include "WatchShaderParams.h"
#include "SleepTimelapse.h"
#include "Level.h"
#include "ScriptEditorSupport.h"
#include "Actor.h"
#include "script_game_object.h"
#include "ai/stalker/ai_stalker.h"
#include "CharacterPhysicsSupport.h"
#include "PHMovementControl.h"
#include "../xrPhysics/IPHStaticGeomShell.h"
#include "patrol_path_storage.h"
#include "xrServer.h"
#include "client_spawn_manager.h"
#include "../xrEngine/IGame_Persistent.h"
#include "game_cl_base.h"
#include "UIGameCustom.h"
#include "../xrUI/Widgets/UIDialogWnd.h"
#include "../xrEngine/date_time.h"
#include "ai_space.h"
#include "level_graph.h"
#include "PHCommander.h"
#include "PHScriptCall.h"
#include "../xrScripts/script_engine.h"
#include "game_cl_single.h"
#include "game_sv_single.h"
#include "FreeMP/game_sv_freemp.h" // COOP
#include "map_manager.h"
#include "map_spot.h"
#include "map_location.h"
#include "GametaskManager.h" // COOP: marks1
#include "GameTask.h" // COOP: tpq1
#include "game_graph.h" // COOP: tpq1
#include "physics_world_scripted.h"
#include "alife_simulator.h"
#include "alife_time_manager.h"
#include "ui/UIGameTutorial.h"
#include "../xrEngine/string_table.h"
#include "ui/UIInventoryUtilities.h"
#include "alife_object_registry.h"
#include "xrServer_Objects_ALife_Monsters.h"
#include "ActorCondition.h"
#include "player_hud.h"
#include "../xrEngine/XR_IOConsole.h"
#include "Inventory.h"
#include "InventoryOwner.h" // COOP: talk12
#include "eatable_item.h" // COOP: med1
#include "trade_parameters.h" // COOP: talk12
#include "../xrScripts/exports/script_ini_file.h" // COOP: talk12
#include "ShootingObject.h"
#include "Weapon.h"
#include "raypick.h"
#include "ai_object_location.h"
#include "inventory_upgrade_manager.h"
#include "ActorHelmet.h"
#include "PickupManager.h"
#include "UIActorMenu.h"
#include "../xrServerEntities/restriction_space.h"
#include "../xrEngine/GameMtlLib.h"
#include "material_manager.h"
#include "../xrCore/Collision/StaticMask.h" // COP_ENGINE_PATCH: COP-ENG-328

using namespace luabind;

// COP_ENGINE_PATCH: COP-ENG-172 - four donor vectors, not a general shader registry.
namespace
{
cop_watch::Params watchShaderParams;
bool set_watch_shader_param(LPCSTR name, float x, float y, float z, float w)
{
    return watchShaderParams.set(name,x,y,z,w);
}
}
// This name sorts after the four existing exports, preserving their ordinals.
extern "C" __declspec(dllexport) BOOL __cdecl xrWatchShaderSnapshot172(unsigned version, float* out, unsigned count)
{
    return watchShaderParams.snapshot(version,out,count) ? TRUE : FALSE;
}

// COP_ENGINE_PATCH: COP-ENG-176 - narrow mount API, bounded and HUD-keyed.
luabind::object get_watch_pose()
{
    auto L = ai().script_engine().lua();
    if (!g_pGameLevel || !g_player_hud || !Actor() || !g_player_hud->WatchAvailable())
        return luabind::object(L);
    auto result = luabind::newtable(L);
    result["hud"] = g_player_hud->section_name().c_str();
    result["offset"] = g_player_hud->WatchOffset();
    result["angles"] = g_player_hud->WatchAngles();
    return result;
}
bool set_watch_pose(LPCSTR hud, const Fvector& offset_mm, const Fvector& angles_deg)
{
    return g_pGameLevel && Actor() && g_player_hud && g_player_hud->SetWatchPose(hud,offset_mm,angles_deg);
}

// COP_ENGINE_PATCH: COP-ENG-180 - watch-only switch; no arm/weapon visibility changes.
bool set_watch_visible(bool visible)
{
    if (!g_pGameLevel || !Actor() || !g_player_hud) return false;
    g_player_hud->SetWatchVisible(visible);
    return true;
}

void show_legs(bool val)
{
	g_player_hud->m_show_legs += val ? 1 : -1;
}

void block_action_script(int cmd) {
	if (g_pGameLevel == nullptr) {
		return;
	}

	Level().block_action(cmd);
}

bool is_block_action_script(int cmd) {
	if (g_pGameLevel == nullptr) {
		return false;
	}

	return Level().is_block_action(cmd);
}

void unblock_action_script(int cmd) {
	if (g_pGameLevel == nullptr) {
		return;
	}

	Level().unblock_action(cmd);
}

void press_action_script(int cmd) {
	if (g_pGameLevel == nullptr) {
		return;
	}

	Level().IR_OnKeyboardPress(cmd);
}

void hold_action_script(int cmd) {
	if (g_pGameLevel == nullptr) {
		return;
	}

	Level().IR_OnKeyboardHold(cmd);
}

void release_action_script(int cmd) {
	if (g_pGameLevel == nullptr) {
		return;
	}

	Level().IR_OnKeyboardRelease(cmd);
}

void LockActorWithCameraRotation_script() {
	if (g_pGameLevel == nullptr) {
		return;
	}

	Level().LockActorWithCameraRotation();
}

void UnLockActor_script() {
	if (g_pGameLevel == nullptr) {
		return;
	}

	Level().UnLockActor();
}

LPCSTR command_line	()
{
	return		(Core.Params);
}
bool IsDynamicMusic()
{
	return !!psActorFlags.test(AF_DYNAMIC_MUSIC);
}

bool IsImportantSave()
{
	return !!psActorFlags.test(AF_IMPORTANT_SAVE);
}

float get_compass_direction()
{
	float compass_angle, p;
	Device.vCameraDirection.getHP(compass_angle, p);

	return compass_angle;
}

#ifdef DEBUG
void check_object(CScriptGameObject* object)
{
	try {
		Msg("check_object %s", object->Name());
	}
	catch (...) {
		object = object;
	}
}


CScriptGameObject* tpfGetActor()
{
	static bool first_time = true;
	if (first_time)
		ai().script_engine().script_log(eLuaMessageTypeError, "Do not use level.actor function!");
	first_time = false;

	CObject* current_entity = Level().CurrentEntity();
	if (CActor* l_tpActor = current_entity != nullptr ? current_entity->cast_actor() : nullptr)
	{
		return (smart_cast<CGameObject*>(l_tpActor)->lua_game_object());
	}
	else
	{
		return 0;
	}
}

CScriptGameObject* get_object_by_name(LPCSTR caObjectName)
{
	static bool first_time = true;
	if (first_time)
	{
		ai().script_engine().script_log(eLuaMessageTypeError, "Do not use level.object function!");
	}

	first_time = false;

	CObject* finded_object = Level().Objects.FindObjectByName(caObjectName);
	if (CGameObject* l_tpGameObject = finded_object != nullptr ? finded_object->cast_game_object() : nullptr)
	{
		return l_tpGameObject->lua_game_object();
	}
	else
	{
		return 0;
	}
}
#endif

CScriptGameObject *get_object_by_id(u16 id)
{
	CGameObject* pGameObject = smart_cast<CGameObject*>(Level().Objects.net_Find(id));
	if (!pGameObject)
	{
		//g_pScriptEngine->print_stack();
		return 0;
	}

	return pGameObject->lua_game_object();
}

LPCSTR get_past_wdesc()
{
	return			(g_pGamePersistent->Environment().Current[0] ? g_pGamePersistent->Environment().Current[0]->m_identifier.c_str() : "null");
}

LPCSTR get_next_wdesc()
{
	return			(g_pGamePersistent->Environment().Current[1] ? g_pGamePersistent->Environment().Current[1]->m_identifier.c_str() : "null");
}

float get_past_wdesc_execution_time()
{
	return			(g_pGamePersistent->Environment().Current[0] ? g_pGamePersistent->Environment().Current[0]->exec_time : -1.f);
}

float get_next_wdesc_execution_time()
{
	return			(g_pGamePersistent->Environment().Current[1] ? g_pGamePersistent->Environment().Current[1]->exec_time : -1.f);
}

float get_weather_game_time()
{
	return			(&g_pGamePersistent->Environment() ? g_pGamePersistent->Environment().GetGameTime() : -1.f);
}

void set_past_wdesc(LPCSTR WeatherSection)
{
	if (&g_pGamePersistent->Environment())
	{
		g_pGamePersistent->Environment().SetEnvDesc(WeatherSection, g_pGamePersistent->Environment().Current[0]);
	}
}

void set_next_wdesc(LPCSTR WeatherSection)
{
	if (&g_pGamePersistent->Environment())
	{
		g_pGamePersistent->Environment().SetEnvDesc(WeatherSection, g_pGamePersistent->Environment().Current[1]);
	}
}

LPCSTR get_weather	()
{
	return			(*g_pGamePersistent->Environment().GetWeather());
}

void set_weather	(LPCSTR weather_name, bool forced)
{
		g_pGamePersistent->Environment().SetWeather(weather_name,forced);
		// COOP: the host mirrors every weather change set by the (solo) weather manager to the clients
		if (!IsGameTypeSingle() && OnServer() && Level().Server)
		{
			if (game_sv_freemp* coop_srv = smart_cast<game_sv_freemp*>(Level().Server->game))
			{
				coop_srv->CoopSyncWeather(weather_name, forced);
			}
		}
}

// COOP: the host mirrors weather effects (surge, psi storm) to the clients (action 0 = start, 1 = start from time, 2 = stop)
static void coop_mirror_wfx(u8 action, LPCSTR weather_name, float time)
{
	if (!IsGameTypeSingle() && OnServer() && Level().Server)
	{
		if (game_sv_freemp* coop_srv = smart_cast<game_sv_freemp*>(Level().Server->game))
		{
			coop_srv->CoopSyncWfx(action, weather_name, time);
		}
	}
}

// COOP: Environment().Current[] is null between CEnvironment::Invalidate() (forced weather, a client time rewind) and the next frame. The host world tick
// (surge_manager:start -> set_weather_fx) can run in that gap -> null read in CEnvironment::SetWeatherFX (host fatal). Select the envs now; if the weather
// is still not ready, the caller skips the effect.
static bool coop_wfx_env_ready()
{
	CEnvironment& e = g_pGamePersistent->Environment();
	if (e.bWFX) return true; // SetWeatherFX returns false by itself
	if (!e.Current[0] || !e.Current[1]) e.SelectEnvs(e.GetGameTime());
	return e.Current[0] && e.Current[1] && e.CurrentWeather;
}
bool set_weather_fx	(LPCSTR weather_name)
{
	if (!coop_wfx_env_ready()) { Msg("! [coop] weather effect skipped: environment not ready"); return false; } // COOP: see coop_wfx_env_ready
		const bool coop_ok = g_pGamePersistent->Environment().SetWeatherFX(weather_name);
		if (coop_ok) coop_mirror_wfx(0, weather_name, 0.f); // COOP
		return		(coop_ok);
}

bool start_weather_fx_from_time	(LPCSTR weather_name, float time)
{
	if (!coop_wfx_env_ready()) { Msg("! [coop] weather effect skipped: environment not ready"); return false; } // COOP: see coop_wfx_env_ready
	const bool coop_ok = g_pGamePersistent->Environment().StartWeatherFXFromTime(weather_name, time);
	if (coop_ok) coop_mirror_wfx(1, weather_name, time); // COOP
	return		(coop_ok);
}

bool is_wfx_playing	()
{
	return			(g_pGamePersistent->Environment().IsWFXPlaying());
}

float get_wfx_time	()
{
	return			(g_pGamePersistent->Environment().wfx_time);
}

void stop_weather_fx()
{
	g_pGamePersistent->Environment().StopWFX();
	coop_mirror_wfx(2, "", 0.f); // COOP
}

// COOP: a client tells the host whether its player stands in a surge shelter (its own ray test); the host reads it with coop_cover_state
static void coop_report_cover(bool covered)
{
	if (IsGameTypeSingle() || OnServer())
		return;
	CActor* coop_actor = smart_cast<CActor*>(Level().CurrentControlEntity());
	if (!coop_actor)
		return;
	NET_Packet P;
	CGameObject::u_EventGen(P, GE_GAME_EVENT, coop_actor->ID());
	P.w_u16(game_sv_freemp::COOP_GAME_EVENT_COVER);
	P.w_u8(covered ? 1 : 0);
	CGameObject::u_EventSend(P);
}

// COOP: host only. Sends a text to every client; they receive it in coop_net.on_message(str) (generic host -> clients channel)
static void coop_broadcast(LPCSTR msg)
{
	if (IsGameTypeSingle() || !OnServer() || !Level().Server || !msg)
		return;
	if (game_sv_freemp* coop_srv = smart_cast<game_sv_freemp*>(Level().Server->game))
		coop_srv->CoopSendLua(msg);
}

// COOP: clients. Called when the host's message arrives (game_cl_freemp.cpp)
void coop_deliver_lua_message(LPCSTR msg)
{
	luabind::functor<void> coop_f;
	if (!ai().script_engine().functor("coop_net.on_message", coop_f))
		return;
	coop_f(msg);
}

// COOP: marks1 -- a shared PDA mark of another player: put it on the local map
static void coop_add_user_mark(LPCSTR level_name, float x, float y, float z, LPCSTR spot_type, bool gps, LPCSTR name)
{
	if (IsGameTypeSingle() || !level_name || !spot_type || !name)
		return;
	Fvector pos;
	pos.set(x, y, z);
	if (gps)
	{
		Level().GameTaskManager()->AddUserMapTask(name, level_name, pos);
		return;
	}
	CMapLocation* ml = Level().MapManager().AddUserLocation(spot_type, level_name, pos);
	ml->SetHint(name);
	ml->SetSerializable(true);
}

// COOP: a client sends a text to the host; the host receives it in coop_net.on_client_message(actor_id, str)
static void coop_send_host(LPCSTR msg)
{
	if (IsGameTypeSingle() || OnServer() || !msg || !msg[0] || xr_strlen(msg) > 900)
		return;
	CActor* coop_actor = smart_cast<CActor*>(Level().CurrentControlEntity());
	if (!coop_actor)
		return;
	NET_Packet P;
	CGameObject::u_EventGen(P, GE_GAME_EVENT, coop_actor->ID());
	P.w_u16(game_sv_freemp::COOP_GAME_EVENT_LUAC);
	P.w_stringZ(msg);
	CGameObject::u_EventSend(P);
}

// COOP: host only. Stops an actor (any player, the host too) from losing health (hits, bleeding, radiation, ...) while the journey window of the group beacon journey is open.
// CEntityCondition::CanBeHarmed() is OnServer() && flag, so only the host's copy of the actor counts. A respawn makes a fresh actor, its flag starts as 'can be harmed'.
static void coop_set_harmless(int id, bool on)
{
	if (IsGameTypeSingle() || !OnServer() || id < 0 || id > 65535)
		return;
	if (CActor* coop_a = smart_cast<CActor*>(Level().Objects.net_Find(static_cast<u16>(id))))
		coop_a->conditions().SetCanBeHarmedState(!on);
}

// COOP: rec3 -- the records of the players inside the world save (host only; on a client / in solo these return nothing). Implemented in game_sv_freemp.cpp.
extern bool coop_rec_is_host();
extern u32 coop_rec_n();
extern LPCSTR coop_rec_nick_at(u32 i);
extern bool coop_rec_data(LPCSTR nick, xr_vector<u8>& out);
extern bool coop_rec_put_data(LPCSTR nick, const u8* d, size_t n, bool locked);
extern u32 coop_rec_snapshot_now(bool refresh);
extern void coop_rec_clear_all();
extern bool coop_rec_check(LPCSTR nick, const u8* d, size_t n, char* text, size_t cap);
extern LPCSTR coop_rec_get_slot();

static int coop_rec_count() { return (int)coop_rec_n(); }
static LPCSTR coop_rec_nick(int i) { return i < 0 ? "" : coop_rec_nick_at((u32)i); }
// the record of a player as a BINARY string (zero bytes inside); "" = none
static luabind::internal_string coop_rec_get(LPCSTR nick)
{
	xr_vector<u8> v;
	if (!nick || !coop_rec_data(nick, v) || v.empty())
		return luabind::internal_string();
	return luabind::internal_string(reinterpret_cast<const char*>(v.data()), v.size());
}
static bool coop_rec_put(LPCSTR nick, const luabind::internal_string& blob, bool locked)
{
	return coop_rec_put_data(nick, reinterpret_cast<const u8*>(blob.data()), blob.size(), locked);
}
static int coop_rec_snapshot() { return (int)coop_rec_snapshot_now(true); }
static void coop_rec_clear() { coop_rec_clear_all(); }
// "ok: ..." or "bad: reason"
static luabind::internal_string coop_rec_check_lua(LPCSTR nick, const luabind::internal_string& blob)
{
	char t[240];
	coop_rec_check(nick, reinterpret_cast<const u8*>(blob.data()), blob.size(), t, sizeof(t));
	return luabind::internal_string(t);
}
static LPCSTR coop_rec_slot() { return coop_rec_get_slot(); }
// COOP: votel1 -- level.coop_clients_busy(): clients that are connecting / loading (host only, else 0); the autosave waits for them
extern u32 coop_clients_not_ready();
static int coop_clients_busy() { return (int)coop_clients_not_ready(); }

// COOP: stalefix1 -- called at the start of a level load of a coop game (CLevel::Load_GameSpecific_Before). A hero of the previous level cannot exist there, but the Lua global
// db.actor can still hold his wrapper (the Lua state lives through in-process reloads); the upgrade manager built right after calls Lua (CScriptGameObject::Money) and read it.
// Only the type of the value is looked at (no call on the object: it is dead). db.script is not loaded yet at the first load of a process: then nothing to do.
void coop_clear_stale_actor()
{
	lua_State* L = ai().script_engine().lua();
	if (!L) return;
	luabind::object db_ns = luabind::get_globals(L)["db"];
	if (db_ns.type() != LUA_TTABLE) return;
	luabind::object stale = db_ns["actor"];
	if (stale.type() == LUA_TNIL) return;
	luabind::functor<void> del_actor;
	if (ai().script_engine().functor("db.del_actor", del_actor)) { del_actor(); Msg("* [coop] stalefix1: stale db.actor cleared before the level load"); }
	else Msg("! [coop] stalefix1: stale db.actor found, but db.del_actor is not available: NOT cleared");
}
// COOP: tph1 -- the console command "tph" (development): a client moves to the host. The work is done in Lua (coop_net.tph): the client asks the host, the host answers with its position.
void coop_tph_cmd()
{
	if (!g_pGameLevel) return;
	luabind::functor<void> tph_fn;
	if (ai().script_engine().functor("coop_net.tph", tph_fn)) tph_fn();
	else Msg("! [coop] tph: coop_net.tph is not available");
}
// COOP: tp2 -- the console commands tpc / tpq / tpqd (development), see coop_net.tp_cmd
void coop_tp_cmd(LPCSTR which)
{
	if (!g_pGameLevel) return;
	luabind::functor<void> tp_fn;
	if (ai().script_engine().functor("coop_net.tp_cmd", tp_fn)) tp_fn(which);
	else Msg("! [coop] %s: coop_net.tp_cmd is not available", which);
}
// COOP: worldinfo1 -- the shared story: the set of info portions of the world (host only), saved with the world by coop_saves.script. Implemented in game_sv_freemp.cpp.
extern LPCSTR coop_world_infos_text();
extern void coop_world_infos_put(LPCSTR text);
static LPCSTR coop_world_infos_get_lua() { return coop_world_infos_text(); }
static void coop_world_infos_put_lua(LPCSTR text) { coop_world_infos_put(text); }
// COOP: corpse2 -- the corpses of the world inside the save (host only), as a BINARY string. Implemented in game_sv_freemp.cpp.
extern bool coop_corpses_get_data(xr_vector<u8>& out);
extern void coop_corpses_put_data(const u8* d, size_t n);
static luabind::internal_string coop_corpses_get_lua()
{
	xr_vector<u8> v;
	if (!coop_corpses_get_data(v) || v.empty())
		return luabind::internal_string();
	return luabind::internal_string(reinterpret_cast<const char*>(v.data()), v.size());
}
static void coop_corpses_put_lua(const luabind::internal_string& blob) { coop_corpses_put_data(reinterpret_cast<const u8*>(blob.data()), blob.size()); }

extern LPCSTR coop_down_mem_get(); // COOP: down5
extern void coop_down_mem_put(LPCSTR text);

// COOP: host. Called when a client's message arrives (game_sv_freemp.cpp)
void coop_deliver_client_lua_message(u16 actor_id, LPCSTR msg)
{
	luabind::functor<void> coop_f;
	if (!ai().script_engine().functor("coop_net.on_client_message", coop_f))
		return;
	coop_f((int)actor_id, msg);
}

// ---- COOP: talk1 -- the dialog with a story NPC for all players (the Lua side is coop_talk.script) ----
extern bool coop_talk_watch_begin(u16 npc_id);
extern void coop_talk_watch_end();
extern bool coop_talk_watch_active();
extern void coop_talk_watch_ping();
extern void coop_talk_mirror_line(LPCSTR speaker, LPCSTR text, bool i_am); // COOP: talk2
extern void coop_talk_mirror_iconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name); // COOP: talk3
extern void coop_talk_set_host(u16 host_id); // COOP: talk2

// host: before a dialog with an NPC starts (CActor::RunTalkDialog). 0 = an ordinary NPC or no Lua side (go on as always), 1 = a shared dialog is registered, 2 = refused
int coop_talk_host_gate(u16 npc_id)
{
	luabind::functor<int> coop_f;
	if (!ai().script_engine().functor("coop_talk.host_gate", coop_f))
		return 0;
	return coop_f((int)npc_id);
}

// host: the NPC did not start the dialog (OfferTalk refused) after the gate said 1
void coop_talk_host_abort(u16 npc_id)
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.host_abort", coop_f))
		coop_f((int)npc_id);
}

// host: a line of the dialog (a phrase of the NPC or the phrase the host chose)
void coop_talk_host_line(LPCSTR speaker, LPCSTR text, bool i_am)
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.host_line", coop_f))
		coop_f(speaker ? speaker : "", text ? text : "", i_am);
}

// host: an iconed line of the dialog ("item received")
void coop_talk_host_iconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name)
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.host_iconed", coop_f))
		coop_f(caption ? caption : "", text ? text : "", texture_name ? texture_name : "", templ_name ? templ_name : "");
}

// host: the talk window closed
void coop_talk_host_end()
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.host_end", coop_f))
		coop_f();
}

// client: F was pressed on an NPC
void coop_talk_client_f(u16 npc_id)
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.client_f", coop_f))
		coop_f((int)npc_id);
}

// level.coop_talk_watch(npc_id, true) = a client starts to listen to the dialog of the host with this NPC (false = stop); returns true if the mode is on
static bool coop_talk_watch_lua(int npc_id, bool on)
{
	if (!on)
	{
		coop_talk_watch_end();
		return false;
	}
	if (npc_id < 0 || npc_id > 65535)
		return false;
	return coop_talk_watch_begin(static_cast<u16>(npc_id));
}

static bool coop_talk_watching_lua() { return coop_talk_watch_active(); }
static void coop_talk_ping_lua() { coop_talk_watch_ping(); }
static void coop_talk_line_lua(LPCSTR speaker, LPCSTR text, bool i_am) { coop_talk_mirror_line(speaker, text, i_am); } // COOP: talk2
static void coop_talk_iconed_lua(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name) { coop_talk_mirror_iconed(caption, text, texture_name, templ_name); } // COOP: talk3
static void coop_talk_set_host_lua(int host_id) { coop_talk_set_host((host_id >= 0 && host_id <= 65535) ? static_cast<u16>(host_id) : u16(0)); } // COOP: talk2

// ---- COOP: talk4 -- class B (a client talks to an ordinary NPC): the host runs the dialog without a window, the client has the live mirror window (UITalkWnd.cpp, coop_talk.script) ----
extern bool coop_talk_remote_begin(u16 npc_id);
extern void coop_talk_rline(bool i_am, LPCSTR raw_text);
extern void coop_talk_rq_clear();
extern void coop_talk_rq_add(LPCSTR raw_text, LPCSTR id, int number, LPCSTR icon, bool icon_ltx, bool finalizer);
extern void coop_talk_rq_done();
extern void coop_talk_set_busy(u16 npc_id, bool on);
extern bool coop_talk_npc_busy(u16 npc_id);
extern int coop_rtalk_begin(u16 npc_id, u16 pl_id, u16 logic_id);
extern bool coop_talk_watch_begin_host(u16 npc_id); // COOP: talk20
extern bool coop_rtalk_pick(u16 pl_id, LPCSTR id);
extern LPCSTR coop_rtalk_poll(u16 pl_id);
extern void coop_rtalk_end(u16 pl_id);
extern bool coop_rtalk_busy(u16 npc_id);

// the engine asks Lua: a client clicked a choice / left the talk window; F on a busy NPC at the host
void coop_talk_client_pick(LPCSTR id)
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.client_pick", coop_f))
		coop_f(id ? id : "");
}

void coop_talk_client_left()
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.client_left", coop_f))
		coop_f();
}

void coop_talk_busy_tip()
{
	luabind::functor<void> coop_f;
	if (ai().script_engine().functor("coop_talk.busy_tip", coop_f))
		coop_f();
}

static u16 coop_u16(int v) { return (v >= 0 && v <= 65535) ? static_cast<u16>(v) : u16(0); }
static bool coop_talk_remote_lua(int npc_id) { return coop_talk_remote_begin(coop_u16(npc_id)); }
static void coop_talk_rq_add_lua(LPCSTR raw_text, LPCSTR id, int number, LPCSTR icon, bool icon_ltx, bool finalizer) { coop_talk_rq_add(raw_text, id, number, icon, icon_ltx, finalizer); }
static void coop_talk_set_busy_lua(int npc_id, bool on) { coop_talk_set_busy(coop_u16(npc_id), on); }
static bool coop_talk_npc_busy_lua(int npc_id) { return coop_talk_npc_busy(coop_u16(npc_id)); }
static int coop_rtalk_begin_lua(int npc_id, int pl_id) { return coop_rtalk_begin(coop_u16(npc_id), coop_u16(pl_id), u16(-1)); }
static int coop_rtalk_begin_as_lua(int npc_id, int pl_id, int logic_id) { return coop_rtalk_begin(coop_u16(npc_id), coop_u16(pl_id), coop_u16(logic_id)); } // COOP: talk20
static bool coop_talk_watch_host_lua(int npc_id) { return coop_talk_watch_begin_host(coop_u16(npc_id)); }
static bool coop_rtalk_pick_lua(int pl_id, LPCSTR id) { return coop_rtalk_pick(coop_u16(pl_id), id); }
static LPCSTR coop_rtalk_poll_lua(int pl_id) { return coop_rtalk_poll(coop_u16(pl_id)); }
static void coop_rtalk_end_lua(int pl_id) { coop_rtalk_end(coop_u16(pl_id)); }
static bool coop_rtalk_busy_lua(int npc_id) { return coop_rtalk_busy(coop_u16(npc_id)); }
// ---- COOP: talk17 -- icon lines of a talk of a client (client side) and the repair of a client item by the host ----
extern void coop_talk_riconed(LPCSTR caption, LPCSTR text, LPCSTR texture_name, LPCSTR templ_name); // UITalkWnd.cpp
extern bool coop_repair_item(u16 item_id); // UIActorMenu_script.cpp (host)
extern bool coop_item_condition(u16 item_id, float condition); // COOP: bench1
extern void coop_repair_refresh(u16 item_id); // UIActorMenu_script.cpp (client)
static bool coop_repair_item_lua(int item_id) { return coop_repair_item(coop_u16(item_id)); }
static bool coop_item_condition_lua(int item_id, float condition) { return coop_item_condition(coop_u16(item_id), condition); } // COOP: bench1
static void coop_repair_refresh_lua(int item_id) { coop_repair_refresh(coop_u16(item_id)); }
extern bool coop_upgrade_install(u16 item_id, LPCSTR upgrade_id); // UIActorMenu_script.cpp (host) // COOP: bunkB2u-lua
extern LPCSTR coop_upgrade_list(u16 item_id); // UIActorMenu_script.cpp (host)
extern void coop_upgrade_apply(u16 item_id, LPCSTR list); // UIActorMenu_script.cpp (client)
static bool coop_upgrade_install_lua(int item_id, LPCSTR upgrade_id) { return coop_upgrade_install(coop_u16(item_id), upgrade_id); }
static LPCSTR coop_upgrade_list_lua(int item_id) { return coop_upgrade_list(coop_u16(item_id)); }
static void coop_upgrade_apply_lua(int item_id, LPCSTR list) { coop_upgrade_apply(coop_u16(item_id), list); }
// ---- COOP: talk12 -- the trade tables of an NPC, host -> client. A client has only a proxy of the NPC (no xr_logic, so trade_manager never set its tables): without
// them the prices of the client window differ from the host and the NPC "sells" items it does not trade (the PDA of Hawaiian).
// level.coop_trade_info(npc_id) (host): "<buy ltx>|<buy section>|<sell ltx>|<sell section>|<buy item condition factor>"; "-" = nothing; the ltx path is relative to $game_config$.
static LPCSTR coop_trade_info_lua(int npc_id)
{
	static xr_string out;
	out.clear();
	if (!g_pGameLevel || IsGameTypeSingle() || !OnServer())
		return out.c_str();
	CObject* o = Level().Objects.net_Find(coop_u16(npc_id));
	CInventoryOwner* io = o ? smart_cast<CInventoryOwner*>(o) : nullptr;
	if (!io)
		return out.c_str();
	const CTradeParameters& tp = io->trade_parameters();
	string32 fbuf;
	xr_sprintf(fbuf, "%.3f", tp.buy_item_condition_factor);
	out += tp.coop_buy_file.size() ? tp.coop_buy_file.c_str() : "-";
	out += "|";
	out += tp.coop_buy_section.size() ? tp.coop_buy_section.c_str() : "-";
	out += "|";
	out += tp.coop_sell_file.size() ? tp.coop_sell_file.c_str() : "-";
	out += "|";
	out += tp.coop_sell_section.size() ? tp.coop_sell_section.c_str() : "-";
	out += "|";
	out += fbuf;
	return out.c_str();
}

// level.coop_trade_apply(npc_id, info, buy_discount, sell_discount) (client): builds the tables of the proxy from what coop_trade_info gave on the host
static bool coop_trade_apply_one(CTradeParameters& tp, LPCSTR file, LPCSTR section, bool buy)
{
	if (!file[0] || !section[0] || !xr_strcmp(file, "-") || !xr_strcmp(section, "-"))
		return false;
	string_path full;
	FS.update_path(full, "$game_config$", file);
	if (!FS.exist(full))
	{
		Msg("! COOP trade: the table file %s does not exist on this machine", file);
		return false;
	}
	CScriptIniFile ini(file, TRUE, TRUE, FALSE);
	if (!ini.section_exist(section))
	{
		Msg("! COOP trade: no section [%s] in %s", section, file);
		return false;
	}
	if (buy)
		tp.process(CTradeParameters::action_buy(0), ini, section);
	else
		tp.process(CTradeParameters::action_sell(0), ini, section);
	return true;
}

static bool coop_trade_apply_lua(int npc_id, LPCSTR info, float buy_discount, float sell_discount)
{
	if (!g_pGameLevel || IsGameTypeSingle() || OnServer() || !info)
		return false;
	CObject* o = Level().Objects.net_Find(coop_u16(npc_id));
	CInventoryOwner* io = o ? smart_cast<CInventoryOwner*>(o) : nullptr;
	if (!io)
		return false;
	CTradeParameters& tp = io->trade_parameters();
	string256 bf, bs, sf, ss;
	string32 fa;
	_GetItem(info, 0, bf, '|');
	_GetItem(info, 1, bs, '|');
	_GetItem(info, 2, sf, '|');
	_GetItem(info, 3, ss, '|');
	_GetItem(info, 4, fa, '|');
	const bool ok_buy = coop_trade_apply_one(tp, bf, bs, true);
	const bool ok_sell = coop_trade_apply_one(tp, sf, ss, false);
	if (fa[0] && xr_strcmp(fa, "-"))
		tp.buy_item_condition_factor = (float)atof(fa);
	tp.coop_buy_discount = (buy_discount > 0.f && buy_discount < 100.f) ? buy_discount : 1.f;
	tp.coop_sell_discount = (sell_discount > 0.f && sell_discount < 100.f) ? sell_discount : 1.f;
	Msg("- COOP trade: tables of [%d]%s: buy %d (%s [%s]) sell %d (%s [%s]) factor %.2f discounts %.2f/%.2f", npc_id, o->cName().c_str(), (int)ok_buy, bf, bs, (int)ok_sell, sf, ss, tp.buy_item_condition_factor, tp.coop_buy_discount, tp.coop_sell_discount);
	return ok_buy || ok_sell;
}

// COOP: talkhint1 -- level.coop_host_talk_npc(): the id of the NPC that the HOST player talks to right now (0 = none); Lua tells the clients (rtbusy) so their hint says "busy"
static int coop_host_talk_npc_lua()
{
	if (IsGameTypeSingle() || !OnServer() || !g_pGameLevel)
		return 0;
	CActor* a = Actor();
	if (!a || !a->IsTalking())
		return 0;
	CInventoryOwner* partner = a->GetTalkPartner();
	CGameObject* go = partner ? smart_cast<CGameObject*>(partner) : nullptr;
	return go ? (int)go->ID() : 0;
}

// COOP: talk2 -- level.coop_tasks_dump(): the tasks of the LOCAL actor as one string (Lua: coop_task.script mirrors them from the host to the clients).
// Records are separated by \x02, fields by \x01: id, state (0 fail, 1 in progress, 2 completed), type, priority, icon, title, description, map location type, map object id (65535 = none).
// The coordinate (GPS) tasks of the player are skipped. The strings are exactly as the task holds them (the client translates them with its own string table).
#include "GametaskManager.h"
#include "GameTask.h"
static LPCSTR coop_tasks_dump()
{
	static xr_string out;
	out.clear();
	if (!g_pGameLevel || !Actor())
		return out.c_str();
	CGameTaskManager* tm = Level().GameTaskManager();
	if (!tm)
		return out.c_str();
	vGameTasks& tasks = tm->GetGameTasks();
	for (vGameTasks::iterator it = tasks.begin(); it != tasks.end(); ++it)
	{
		CGameTask* t = it->getGameTask();
		if (!t || !t->m_ID.size() || t->IsUserMapTask())
			continue;
		char num[32];
		if (!out.empty())
			out += '\x02';
		out += t->m_ID.c_str();
		out += '\x01';
		xr_sprintf(num, "%d", (int)t->GetTaskState());
		out += num;
		out += '\x01';
		xr_sprintf(num, "%d", (int)t->GetTaskType());
		out += num;
		out += '\x01';
		xr_sprintf(num, "%u", (unsigned)t->m_priority);
		out += num;
		out += '\x01';
		if (t->m_icon_texture_name.size())
			out += t->m_icon_texture_name.c_str();
		out += '\x01';
		if (t->m_Title.size())
			out += t->m_Title.c_str();
		out += '\x01';
		if (t->m_Description.size())
			out += t->m_Description.c_str();
		out += '\x01';
		if (t->m_map_location.size())
			out += t->m_map_location.c_str();
		out += '\x01';
		xr_sprintf(num, "%u", (unsigned)t->m_map_object_id);
		out += num;
	}
	return out.c_str();
}

// level.coop_give_item(actor_id, section): host only. The item is created in the inventory of ANY player (the same as the start kit / the F1 spawner of the host). true = created
static bool coop_give_item(int actor_id, LPCSTR section)
{
	if (IsGameTypeSingle() || !OnServer() || !Level().Server || actor_id < 0 || actor_id > 65535 || !section || !section[0])
		return false;
	if (!Level().Server->ID_to_entity(static_cast<u16>(actor_id)))
		return false;
	if (game_sv_freemp* coop_srv = smart_cast<game_sv_freemp*>(Level().Server->game))
		return coop_srv->SpawnItemToActor(static_cast<u16>(actor_id), section) != nullptr;
	return false;
}

// COOP: med1 -- radial menu "Help". level.coop_med_apply(section): on the machine of the PATIENT: the effects of a medicine section as if he had used the item himself
// (health, bleeding, radiation ... and boosters: the same calls as CEatableItem::UseBy / EatableEffects). false = nothing applied (an earlier medicine still acts, wrong section, no actor).
static bool coop_med_apply(LPCSTR sect)
{
	CActor* actor = Level().CurrentControlEntity() ? Level().CurrentControlEntity()->cast_actor() : nullptr;
	if (IsGameTypeSingle() || !actor || !sect || !sect[0] || !pSettings->section_exist(sect))
		return false;
	SMedicineInfluenceValues V;
	V.Load(sect);
	Msg("- COOP med: apply [%s] on local actor [%d]: health %.3f (+%.3f) radiation %.3f (%+.3f) wounds_heal %.2f time %.2f", sect, (int)actor->ID(), actor->conditions().GetHealth(), V.fHealth, actor->conditions().GetRadiation(), V.fRadiation, V.fWoundsHeal, V.fTimeTotal);
	if (!actor->conditions().ApplyInfluence(V, sect, true))
	{
		Msg("- COOP med: apply [%s] refused (an earlier medicine is still in progress)", sect);
		return false;
	}
	for (u8 i = 0; i < (u8)eBoostMaxCount; i++)
	{
		if (pSettings->line_exist(sect, ef_boosters_section_names[i]))
		{
			SBooster B;
			B.Load(sect, (EBoostParams)i);
			actor->conditions().ApplyBooster(B, sect, true);
		}
	}
	return true;
}

// COOP: med5 -- level.coop_med_apply_remote(actor_id, section): HOST only. After the patient (a client) applied the medicine on his own machine, the same medicine goes to the SERVER copy of that player
// (the original game does both for a self-use of a client: the owner applies it, the server runs CEatableItem::UseBy on the remote actor).
static bool coop_med_apply_remote(int actor_id, LPCSTR sect)
{
	if (IsGameTypeSingle() || !OnServer() || actor_id < 0 || actor_id > 65535 || !sect || !sect[0] || !pSettings->section_exist(sect))
		return false;
	CObject* obj = Level().Objects.net_Find(static_cast<u16>(actor_id));
	CActor* actor = (obj && !obj->getDestroy()) ? smart_cast<CActor*>(obj) : nullptr;
	if (!actor || obj == Level().CurrentControlEntity())
		return false;
	SMedicineInfluenceValues V;
	V.Load(sect);
	Msg("- COOP med: server copy of [%d]: [%s] health %.3f (+%.3f) radiation %.3f (%+.3f)", actor_id, sect, actor->conditions().GetHealth(), V.fHealth, actor->conditions().GetRadiation(), V.fRadiation);
	const bool ok = actor->conditions().ApplyInfluence(V, sect, false);
	for (u8 i = 0; i < (u8)eBoostMaxCount; i++)
	{
		if (pSettings->line_exist(sect, ef_boosters_section_names[i]))
		{
			SBooster B;
			B.Load(sect, (EBoostParams)i);
			actor->conditions().ApplyBooster(B, sect, false);
		}
	}
	return ok;
}

// COOP: down2 -- level.coop_is_down(actor_id): is this player knocked down (any machine)
static CActor* coop_down_actor(int actor_id)
{
	if (IsGameTypeSingle() || actor_id < 0 || actor_id > 65535)
		return nullptr;
	CObject* obj = Level().Objects.net_Find(static_cast<u16>(actor_id));
	return (obj && !obj->getDestroy()) ? smart_cast<CActor*>(obj) : nullptr;
}

// COOP: floor1 -- health floor of one actor (0 = off), see CEntityCondition::UpdateCondition
static void coop_set_health_floor(int actor_id, float floor)
{
	CActor* actor = coop_down_actor(actor_id);
	if (actor)
		actor->m_coop_health_floor = floor > 0.f ? floor : 0.f;
}

// COOP: tpq1 -- the quest selected in the PDA of THIS machine
extern shared_str g_coop_pda_task; // COOP: tpq2 (GametaskManager.cpp)
static LPCSTR coop_active_task_id_lua()
{
	if (!g_pGameLevel) return "";
	if (g_coop_pda_task.size()) // COOP: tpq2 -- the quest clicked in the PDA comes first
	{
		CGameTask* picked = Level().GameTaskManager()->HasGameTask(g_coop_pda_task, true);
		if (picked) return picked->m_ID.c_str();
	}
	CGameTask* task = Level().GameTaskManager()->ActiveTask(eTaskTypeStoryline);
	if (!task) task = Level().GameTaskManager()->ActiveTask(eTaskTypeAdditional);
	return task ? task->m_ID.c_str() : "";
}

// COOP: tpq1 -- where the mark of a task points: "level;x;y;z" ("" = no mark). y is 0 for a mark that has only map coordinates.
static LPCSTR coop_task_target_lua(LPCSTR task_id)
{
	static string256 res;
	res[0] = 0;
	if (!g_pGameLevel || !task_id || !task_id[0]) return res;
	CGameTask* task = Level().GameTaskManager()->HasGameTask(shared_str(task_id), true);
	if (!task) return res;
	CMapLocation* ml = task->LinkedMapLocation();
	if (!ml) return res;
	Fvector pos;
	shared_str lvl;
	bool found = false;
	if (!ml->IsUserDefined())
	{
		if (ai().get_alife() && ai().get_game_graph()) // the host knows every object
		{
			CSE_ALifeDynamicObject* se = ai().alife().objects().object(ml->ObjectID(), true);
			if (se)
			{
				pos = se->draw_level_position();
				lvl = ai().game_graph().header().level(ai().game_graph().vertex(se->m_tGraphID)->level_id()).name();
				found = true;
			}
		}
		CObject* obj = Level().Objects.net_Find(ml->ObjectID());
		if (obj) // online: the exact position
		{
			pos = obj->Position();
			lvl = Level().name();
			found = true;
		}
	}
	if (!found)
	{
		const Fvector2 p = ml->GetPosition();
		if (fis_zero(p.x) && fis_zero(p.y)) return res;
		pos.set(p.x, 0.f, p.y);
		lvl = ml->GetLevelName().size() ? ml->GetLevelName() : Level().name();
	}
	xr_sprintf(res, "%s;%.3f;%.3f;%.3f", lvl.c_str(), pos.x, pos.y, pos.z);
	return res;
}

// COOP: tpq1 -- a place to stand: the level graph point near (dist = 0) or dist meters away from a target. "x;y;z" or "". Needs the level graph (the host).
static LPCSTR coop_ground_point_lua(float x, float y, float z, float dist)
{
	static string256 res;
	res[0] = 0;
	if (!g_pGameLevel || !ai().get_level_graph()) return res;
	const ILevelGraph& graph = ai().level_graph();
	const u32 count = graph.header().vertex_count();
	const bool has_y = !fis_zero(y);
	u32 best = u32(-1);
	float best_score = flt_max;
	for (u32 i = 0; i < count; ++i)
	{
		const Fvector p = graph.vertex_position(i);
		const float dx = p.x - x, dz = p.z - z;
		float score = _abs(_sqrt(dx * dx + dz * dz) - dist);
		if (has_y) score += _abs(p.y - y) * (dist > 0.f ? 0.3f : 1.f);
		if (score >= best_score) continue;
		if (dist > 0.f) // flat open ground: all four neighbours, almost no height step, no roof
		{
			const ILevelGraph::CVertex* v = graph.vertex(i);
			for (int j = 0; j < 4; ++j)
			{
				const u32 n = v->link(j);
				if (!graph.valid_vertex_id(n)) { score += 2.f; continue; }
				score += _min(_abs(graph.vertex_position(n).y - p.y) * 6.f, 3.f);
			}
			if (score >= best_score) continue;
			collide::rq_result hit;
			Fvector from = p;
			from.y += 1.f;
			if (Level().ObjectSpace.RayPick(from, Fvector().set(0.f, 1.f, 0.f), 30.f, collide::rqtStatic, hit, nullptr))
				score += 8.f;
		}
		if (score < best_score) { best_score = score; best = i; }
	}
	if (best == u32(-1)) return res;
	const Fvector p = graph.vertex_position(best);
	xr_sprintf(res, "%.3f;%.3f;%.3f", p.x, p.y, p.z);
	return res;
}

static bool coop_is_down(int actor_id)
{
	CActor* actor = coop_down_actor(actor_id);
	return actor && actor->CoopDowned();
}

// COOP: down2 -- level.coop_revive(actor_id): HOST only, stand a knocked down player up
static bool coop_revive(int actor_id)
{
	CActor* actor = coop_down_actor(actor_id);
	if (!OnServer() || !actor || !actor->CoopDowned() || !actor->g_Alive())
		return false;
	actor->CoopDownRevive();
	return true;
}

// COOP: down9 -- level.coop_help(helper_id, target_id, seconds): HOST only. seconds > 0: the helper kneels by the downed man and his death timer stands; 0: stop
static bool coop_help(int helper_id, int target_id, float seconds)
{
	if (!OnServer())
		return false;
	CActor* helper = coop_down_actor(helper_id);
	CActor* target = coop_down_actor(target_id);
	if (helper)
	{
		helper->CoopSetHelp(seconds);
		helper->CoopDownSend(5, seconds);
	}
	if (target && target->CoopDowned())
		target->CoopDownSend(6, seconds);
	return helper && target;
}

// COOP: down9 -- level.coop_is_helping(actor_id): false after a hit has stopped the help
static bool coop_is_helping(int actor_id)
{
	CActor* actor = coop_down_actor(actor_id);
	return actor && actor->CoopHelping();
}

// COOP: med1 -- level.coop_med_consume(item_id): on the machine of the HELPER (the owner of the item): one use is spent, the item is destroyed when empty. false = no such item in MY inventory.
// COOP: med5 -- now level.coop_med_consume(item_id, helper_id) works on ANY machine: only the machine that OWNS the item (Local()) can destroy it (GE_DESTROY is checked on the server by owner),
// the other machines only keep the counters in step. The host calls it for the item of a client helper, the helper's own machine calls it too.
static bool coop_med_consume(int item_id, int helper_id)
{
	if (IsGameTypeSingle() || item_id < 0 || item_id > 65535 || helper_id < 0 || helper_id > 65535)
		return false;
	CObject* obj = Level().Objects.net_Find(static_cast<u16>(item_id));
	CEatableItem* item = (obj && !obj->getDestroy()) ? smart_cast<CEatableItem*>(obj) : nullptr;
	if (!item || !item->object().H_Parent() || item->object().H_Parent()->ID() != static_cast<u16>(helper_id))
	{
		Msg("- COOP med: consume item [%d] of [%d]: not found or not his (%s)", item_id, helper_id, obj ? obj->cName().c_str() : "no object");
		return false;
	}
	Msg("- COOP med: consume item [%d]%s of [%d]: local=%d server=%d uses %d", item_id, obj->cName().c_str(), helper_id, (int)obj->Local(), (int)OnServer(), (int)item->GetRemainingUses());
	item->CoopSpendUse();
	return true;
}

// COOP: swap1 -- radial menu "Give gear". level.coop_item_to_ruck(item_id): an item of MY actor that lies in a slot or on the belt goes to the backpack
// (the same event the inventory window sends, GEG_PLAYER_ITEM2RUCK; the server sends it to every machine). false = not my item or it is already in the backpack.
static bool coop_item_to_ruck(int item_id)
{
	CActor* actor = Level().CurrentControlEntity() ? Level().CurrentControlEntity()->cast_actor() : nullptr;
	if (IsGameTypeSingle() || !actor || item_id < 0 || item_id > 65535)
		return false;
	CObject* obj = Level().Objects.net_Find(static_cast<u16>(item_id));
	CInventoryItem* item = (obj && !obj->getDestroy()) ? smart_cast<CInventoryItem*>(obj) : nullptr;
	if (!item || !item->object().H_Parent() || item->object().H_Parent()->ID() != actor->ID())
	{
		Msg("- COOP swap: to ruck item [%d]: not found or not mine", item_id);
		return false;
	}
	if (!actor->inventory().InSlot(item) && !actor->inventory().InBelt(item))
		return false;
	NET_Packet P;
	CGameObject::u_EventGen(P, GEG_PLAYER_ITEM2RUCK, actor->ID());
	P.w_u16(item->object().ID());
	CGameObject::u_EventSend(P);
	Msg("- COOP swap: item [%d] %s goes to the backpack", item_id, obj->cName().c_str());
	return true;
}

// COOP: swap3 -- gear exchange. level.coop_max_carry(actor_id): the weight limit of ANY player's actor known on this machine, the number the inventory window
// shows as "max" (base limit + outfit + backpack + artefacts on the belt). 0 = unknown.
static float coop_max_carry(int actor_id)
{
	if (IsGameTypeSingle() || actor_id < 0 || actor_id > 65535)
		return 0.f;
	CObject* obj = Level().Objects.net_Find(static_cast<u16>(actor_id));
	CInventoryOwner* owner = (obj && !obj->getDestroy()) ? smart_cast<CInventoryOwner*>(obj) : nullptr;
	return owner ? owner->MaxCarryWeight() : 0.f;
}

// COOP: swap5 -- the gear exchange in the engine window (the trade window of the engine in the exchange mode); the session is in coop_swap.script
static bool coop_swap_open(int partner_id)
{
	if (IsGameTypeSingle() || partner_id < 0 || partner_id > 65535 || !CurrentGameUI())
		return false;
	CObject* obj = Level().Objects.net_Find(static_cast<u16>(partner_id));
	CInventoryOwner* partner = (obj && !obj->getDestroy()) ? smart_cast<CInventoryOwner*>(obj) : nullptr;
	if (!partner)
		return false;
	return CurrentGameUI()->ActorMenu().CoopSwapOpen(partner);
}

static void coop_swap_close()
{
	if (CurrentGameUI())
		CurrentGameUI()->ActorMenu().CoopSwapClose();
}

static void coop_swap_view(LPCSTR partner_ids, LPCSTR text_me, LPCSTR text_partner, LPCSTR money_partner, LPCSTR button_text)
{
	if (CurrentGameUI())
		CurrentGameUI()->ActorMenu().CoopSwapView(partner_ids, text_me, text_partner, money_partner, button_text);
}

static void coop_swap_clear()
{
	if (CurrentGameUI())
		CurrentGameUI()->ActorMenu().CoopSwapClear();
}

static bool coop_swap_is_open()
{
	return CurrentGameUI() && CurrentGameUI()->ActorMenu().CoopSwapIsOpen();
}

// COOP: host only. -1 = unknown or stale report, 0 = exposed, 1 = in a shelter
static int coop_cover_state(u16 actor_id)
{
	if (IsGameTypeSingle() || !OnServer() || !Level().Server)
		return -1;
	if (game_sv_freemp* coop_srv = smart_cast<game_sv_freemp*>(Level().Server->game))
		return coop_srv->CoopGetCover(actor_id);
	return -1;
}

void set_time_factor(float time_factor)
{
	if (!OnServer())
		return;

	Level().Server->game->SetGameTimeFactor(time_factor);
}

float get_time_factor()
{
	return			(Level().GetGameTimeFactor());
}

void set_global_time_factor(float tf) {
	if (!OnServer())
		return;

	Device.time_factor(tf);
}

float get_global_time_factor() { return (Device.time_factor()); }

// COOP: sleep2 -- a client speeds up its own world while it watches the sleep timelapse
void coop_set_local_time_factor(float tf) {
	clamp(tf, 0.001f, 1000.f);
	Device.time_factor(tf);
}

// COOP: sleep3 -- take the sleeping pill that waited for the vote (with its animation)
extern u16 g_coop_approved_eat;
bool coop_eat_approved(u16 item_id) {
	if (!Actor())
		return false;
	PIItem item = Actor()->inventory().get_object_by_id(item_id);
	if (!item)
		return false;
	g_coop_approved_eat = item_id;
	return Actor()->inventory().ClientEat(item);
}

void set_game_difficulty(ESingleGameDifficulty dif)
{
	g_SingleGameDifficulty		= dif;
	game_cl_Single* game		= smart_cast<game_cl_Single*>(Level().game); VERIFY(game);
	game->OnDifficultyChanged	();
}
ESingleGameDifficulty get_game_difficulty()
{
	return g_SingleGameDifficulty;
}

u32 get_time_days()
{
	u32 year = 0, month = 0, day = 0, hours = 0, mins = 0, secs = 0, milisecs = 0;
	split_time((g_pGameLevel && Level().game) ? Level().GetGameTime() : ai().alife().time_manager().game_time(), year, month, day, hours, mins, secs, milisecs);
	return			day;
}

u32 get_time_hours()
{
	u32 year = 0, month = 0, day = 0, hours = 0, mins = 0, secs = 0, milisecs = 0;
	split_time((g_pGameLevel && Level().game) ? Level().GetGameTime() : ai().alife().time_manager().game_time(), year, month, day, hours, mins, secs, milisecs);
	return			hours;
}

u32 get_time_minutes()
{
	u32 year = 0, month = 0, day = 0, hours = 0, mins = 0, secs = 0, milisecs = 0;
	split_time((g_pGameLevel && Level().game) ? Level().GetGameTime() : ai().alife().time_manager().game_time(), year, month, day, hours, mins, secs, milisecs);
	return			mins;
}

void change_game_time(u32 days, u32 hours, u32 mins)
{
	// COOP: time jump. In a coop session Level().Server->game is not game_sv_Single, so the solo code below did nothing and
	// level.change_game_time (the beacon journey) did not move the clock. The coop world clock is the A-Life clock (game_sv_freemp::GetGameTime),
	// the server exports it to the clients with every update. Only the host has A-Life; a client has no Level().Server and must not touch it.
	if (!IsGameTypeSingle())
	{
		if (OnServer() && Level().Server && ai().get_alife() && ai().alife().initialized())
		{
			u32 coop_value = days*86400+hours*3600+mins*60;
			g_pGamePersistent->Environment().ChangeGameTime(static_cast<float>(coop_value));
			ai().get_alife()->time_manager().change_game_time(coop_value*1000);
		}
		return;
	}
	game_sv_Single	*tpGame = smart_cast<game_sv_Single *>(Level().Server->game);
	if(tpGame && ai().get_alife())
	{
		u32 value		= days*86400+hours*3600+mins*60;
		float fValue	= static_cast<float> (value);
		value			*= 1000;//msec		
		g_pGamePersistent->Environment().ChangeGameTime(fValue);
		tpGame->alife().time_manager().change_game_time(value);
	}
}

float high_cover_in_direction(u32 level_vertex_id, const Fvector &direction)
{
    if (!ai().level_graph().valid_vertex_id(level_vertex_id)) {
        return 0.0f;
    }

	float			y,p;
	direction.getHP	(y,p);
	return			(ai().level_graph().high_cover_in_direction(y,level_vertex_id));
}

float low_cover_in_direction(u32 level_vertex_id, const Fvector &direction)
{
    if (!ai().level_graph().valid_vertex_id(level_vertex_id)) {
        return 0.0f;
    }

	float			y,p;
	direction.getHP	(y,p);
	return			(ai().level_graph().low_cover_in_direction(y,level_vertex_id));
}

float rain_factor()
{
	return			(g_pGamePersistent->Environment().CurrentEnv->rain_density);
}

u32	vertex_in_direction(u32 level_vertex_id, Fvector direction, float max_distance)
{
    if (!ai().level_graph().valid_vertex_id(level_vertex_id)) {
        return u32(-1);
    }

	direction.normalize_safe();
	direction.mul	(max_distance);
	Fvector			start_position = ai().level_graph().vertex_position(level_vertex_id);
	Fvector			finish_position = Fvector(start_position).add(direction);
	u32				result_ = u32(-1);
	ai().level_graph().farthest_vertex_in_direction(level_vertex_id,start_position,finish_position,result_,0);
	return			(ai().level_graph().valid_vertex_id(result_) ? result_ : level_vertex_id);
}

Fvector vertex_position(u32 level_vertex_id)
{
    if (!ai().level_graph().valid_vertex_id(level_vertex_id)) {
        return Fvector{};
    }
	return			(ai().level_graph().vertex_position(level_vertex_id));
}

void map_add_object_spot(u16 id, LPCSTR spot_type, LPCSTR text)
{
	CMapLocation* ml = Level().MapManager().AddMapLocation(spot_type,id);
	if ( xr_strlen(text) )
	{
		ml->SetHint(text);
	}
}

void map_add_object_spot_ser(u16 id, LPCSTR spot_type, LPCSTR text)
{
	CMapLocation* ml = Level().MapManager().AddMapLocation(spot_type,id);

	if (text && xr_strlen(text))
			ml->SetHint(text);

	ml->SetSerializable(true);
}

void map_change_spot_hint(u16 id, LPCSTR spot_type, LPCSTR text)
{
	CMapLocation* ml	= Level().MapManager().GetMapLocation(spot_type, id);
	if(!ml)				return;
	ml->SetHint			(text);
}

void map_remove_object_spot(u16 id, LPCSTR spot_type)
{
	Level().MapManager().RemoveMapLocation(spot_type, id);
}

u16 map_has_object_spot(u16 id, LPCSTR spot_type)
{
	return Level().MapManager().HasMapLocation(spot_type, id);
}

// COOP: a map mark by coordinates (no object needed). A pure client has no A-Life, a mark bound to an object is actual there only while the object
// is online, so lz_orders puts the mark of a far dropbox by its coordinates. The id comes from AddUserLocation (a local high range on a client).
u16 coop_map_add_user_spot(LPCSTR spot_type, LPCSTR level_name, float x, float y, float z, LPCSTR text)
{
	Fvector position;
	position.set(x, y, z);
	CMapLocation* ml = Level().MapManager().AddUserLocation(spot_type, level_name, position);
	if (!ml)
		return u16(-1);
	if (text && xr_strlen(text))
		ml->SetHint(text);
	return ml->ObjectID();
}

void coop_map_remove_user_spot(LPCSTR spot_type, u16 id)
{
	Level().MapManager().RemoveMapLocation(spot_type, id);
}

bool coop_map_has_user_spot(LPCSTR spot_type, u16 id)
{
	return Level().MapManager().HasMapLocation(spot_type, id);
}

CMapManager* get_map_manager()
{
	return &Level().MapManager();
}

bool patrol_path_exists(LPCSTR patrol_path)
{
	return		(!!ai().patrol_paths().path(patrol_path,true));
}

LPCSTR get_name()
{
	return		(*Level().name());
}

void prefetch_sound	(LPCSTR name)
{
	Level().PrefetchSound(name);
}


CClientSpawnManager	&get_client_spawn_manager()
{
	return		(Level().client_spawn_manager());
}

void start_stop_menu(CUIDialogWnd* pDialog, bool bDoHideIndicators)
{
	if(pDialog->IsShown())
		pDialog->HideDialog();
	else
		pDialog->ShowDialog(bDoHideIndicators);
}


void add_dialog_to_render(CUIDialogWnd* pDialog)
{
	CurrentGameUI()->AddDialogToRender(pDialog);
}

void remove_dialog_to_render(CUIDialogWnd* pDialog)
{
	CurrentGameUI()->RemoveDialogToRender(pDialog);
}

CUIDialogWnd* main_input_receiver()
{
	return CurrentGameUI()->TopInputReceiver();
}

void hide_indicators()
{
	if(CurrentGameUI())
	{
		CurrentGameUI()->HideShownDialogs();
		CurrentGameUI()->ShowGameIndicators(false);
		CurrentGameUI()->ShowCrosshair(false);
	}
	psActorFlags.set(AF_DISABLE_CONDITION_TEST, TRUE);
}

void hide_indicators_safe()
{
	if(CurrentGameUI())
	{
		CurrentGameUI()->ShowGameIndicators(false);
		CurrentGameUI()->ShowCrosshair(false);

		CurrentGameUI()->OnExternalHideIndicators();
	}
	psActorFlags.set(AF_DISABLE_CONDITION_TEST, TRUE);
}

void show_indicators()
{
	if(CurrentGameUI())
	{
		CurrentGameUI()->ShowGameIndicators(true);
		CurrentGameUI()->ShowCrosshair(true);
	}
	psActorFlags.set(AF_DISABLE_CONDITION_TEST, FALSE);
}

void show_weapon(bool b)
{
	psHUD_Flags.set	(HUD_WEAPON_RT2, b);
}

bool is_level_present()
{
	return (!!g_pGameLevel);
}

void add_call(const luabind::functor<bool> &condition,const luabind::functor<void> &action)
{
	luabind::functor<bool>		_condition = condition;
	luabind::functor<void>		_action = action;
	CPHScriptCondition	* c=new CPHScriptCondition(_condition);
	CPHScriptAction		* a=new CPHScriptAction(_action);
	Level().ph_commander_scripts().add_call(c,a);
}

void remove_call(const luabind::functor<bool> &condition,const luabind::functor<void> &action)
{
	CPHScriptCondition	c(condition);
	CPHScriptAction		a(action);
	Level().ph_commander_scripts().remove_call(&c,&a);
}

void add_call(const luabind::object &lua_object, LPCSTR condition,LPCSTR action)
{
//	try{	
//		CPHScriptObjectCondition	*c=new CPHScriptObjectCondition(lua_object,condition);
//		CPHScriptObjectAction		*a=new CPHScriptObjectAction(lua_object,action);
		luabind::functor<bool>		_condition = object_cast<luabind::functor<bool> >(lua_object[condition]);
		luabind::functor<void>		_action = object_cast<luabind::functor<void> >(lua_object[action]);
		CPHScriptObjectConditionN	*c=new CPHScriptObjectConditionN(lua_object,_condition);
		CPHScriptObjectActionN		*a=new CPHScriptObjectActionN(lua_object,_action);
		Level().ph_commander_scripts().add_call_unique(c,c,a,a);
//	}
//	catch(...)
//	{
//		Msg("add_call excepted!!");
//	}
}

void remove_call(const luabind::object &lua_object, LPCSTR condition,LPCSTR action)
{
	CPHScriptObjectCondition	c(lua_object,condition);
	CPHScriptObjectAction		a(lua_object,action);
	Level().ph_commander_scripts().remove_call(&c,&a);
}

void add_call(const luabind::object &lua_object, const luabind::functor<bool> &condition,const luabind::functor<void> &action)
{

	CPHScriptObjectConditionN	*c=new CPHScriptObjectConditionN(lua_object,condition);
	CPHScriptObjectActionN		*a=new CPHScriptObjectActionN(lua_object,action);
	Level().ph_commander_scripts().add_call(c,a);
}

void remove_call(const luabind::object &lua_object, const luabind::functor<bool> &condition,const luabind::functor<void> &action)
{
	CPHScriptObjectConditionN	c(lua_object,condition);
	CPHScriptObjectActionN		a(lua_object,action);
	Level().ph_commander_scripts().remove_call(&c,&a);
}

void remove_calls_for_object(const luabind::object &lua_object)
{
	CPHSriptReqObjComparer c(lua_object);
	Level().ph_commander_scripts().remove_calls(&c);
}

cphysics_world_scripted* physics_world_scripted()
{
	return	get_script_wrapper<cphysics_world_scripted>(*physics_world());
}
CEnvironment *environment()
{
	return		(g_pGamePersistent->pEnvironment);
}

CEnvDescriptor *current_environment(CEnvironment *self_)
{
	return		(self_->CurrentEnv);
}
extern bool g_bDisableAllInput;
void disable_input()
{
	g_bDisableAllInput = true;
#ifdef DEBUG
	Msg("input disabled");
#endif // #ifdef DEBUG
}
void enable_input()
{
	g_bDisableAllInput = false;
#ifdef DEBUG
	Msg("input enabled");
#endif // #ifdef DEBUG
}

void spawn_phantom(const Fvector &position)
{
	Level().spawn_item("m_phantom", position, u32(-1), u16(-1), false);
}

Fbox get_bounding_volume()
{
	return Level().ObjectSpace.GetBoundingVolume();
}

void iterate_sounds					(LPCSTR prefix, u32 max_count, const CScriptCallbackEx<void> &callback)
{
	for (int j=0, N = _GetItemCount(prefix); j<N; ++j) {
		string_path					fn, s;
		LPSTR						S = (LPSTR)&s;
		_GetItem					(prefix,j,s);
		if (FS.exist(fn,"$game_sounds$",S,".ogg"))
			callback				(prefix);

		for (u32 i=0; i<max_count; ++i)
		{
			string_path					name;
			xr_sprintf					(name,"%s%d",S,i);
			if (FS.exist(fn,"$game_sounds$",name,".ogg"))
				callback			(name);
		}
	}
}

void iterate_sounds1				(LPCSTR prefix, u32 max_count, luabind::functor<void> functor)
{
	CScriptCallbackEx<void>		temp;
	temp.set					(functor);
	iterate_sounds				(prefix,max_count,temp);
}

void iterate_sounds2				(LPCSTR prefix, u32 max_count, luabind::object object, luabind::functor<void> functor)
{
	CScriptCallbackEx<void>		temp;
	temp.set					(functor,object);
	iterate_sounds				(prefix,max_count,temp);
}

#include "ActorEffector.h"
float add_cam_effector(LPCSTR fn, int id, bool cyclic, LPCSTR cb_func)
{
	CAnimatorCamEffectorScriptCB* e		= new CAnimatorCamEffectorScriptCB(cb_func);
	e->SetType					((ECamEffectorType)id);
	e->SetCyclic				(cyclic);
	e->Start					(fn);
	Actor()->Cameras().AddCamEffector(e);
	return						e->GetAnimatorLength();
}

float add_cam_effector_without_fov(LPCSTR fn, int id, bool cyclic, LPCSTR cb_func)
{
	CAnimatorCamEffectorScriptCB* e = new CAnimatorCamEffectorScriptCB(cb_func);
	e->m_bAbsolutePositioning = true;
	e->SetType((ECamEffectorType)id);
	e->SetCyclic(cyclic);
	e->Start(fn);
	Actor()->Cameras().AddCamEffector(e);
	return						e->GetAnimatorLength();
}

float add_cam_effector2(LPCSTR fn, int id, bool cyclic, LPCSTR cb_func, float cam_fov)
{
	CAnimatorCamEffectorScriptCB* e		= new CAnimatorCamEffectorScriptCB(cb_func);
	e->m_bAbsolutePositioning	= true;
	e->m_fov					= cam_fov;
	e->SetType					((ECamEffectorType)id);
	e->SetCyclic				(cyclic);
	e->Start					(fn);
	Actor()->Cameras().AddCamEffector(e);
	return						e->GetAnimatorLength();
}

void remove_cam_effector(int id)
{
	Actor()->Cameras().RemoveCamEffector((ECamEffectorType)id );
}
		
float get_snd_volume()
{
	return psSoundVFactor;
}

void set_snd_volume(float v)
{
	psSoundVFactor = v;
	clamp(psSoundVFactor,0.0f,1.0f);
}
#include "actor_statistic_mgr.h"
void add_actor_points(LPCSTR sect, LPCSTR detail_key, int cnt, int pts)
{
	return Actor()->StatisticMgr().AddPoints(sect, detail_key, cnt, pts);
}

void add_actor_points_str(LPCSTR sect, LPCSTR detail_key, LPCSTR str_value)
{
	return Actor()->StatisticMgr().AddPoints(sect, detail_key, str_value);
}

int get_actor_points(LPCSTR sect)
{
	return Actor()->StatisticMgr().GetSectionPoints(sect);
}



#include "ActorEffector.h"
void add_complex_effector(LPCSTR section, int id)
{
	AddEffector(Actor(),id, section);
}

void remove_complex_effector(int id)
{
	RemoveEffector(Actor(),id);
}

#include "PostprocessAnimator.h"
void add_pp_effector(LPCSTR fn, int id, bool cyclic)
{
	if (!Actor()) return; // COOP: no actor yet (host before spawn): the world tick starts the weather manager without a player
	CPostprocessAnimator* pp		= new CPostprocessAnimator(id, cyclic);
	pp->Load						(fn);
	Actor()->Cameras().AddPPEffector	(pp);
}

void remove_pp_effector(int id)
{
	if (!Actor()) return; // COOP: no actor yet (host before spawn): the world tick starts the weather manager without a player
	CPostprocessAnimator*	pp	= smart_cast<CPostprocessAnimator*>(Actor()->Cameras().GetPPEffector((EEffectorPPType)id));

	if(pp) pp->Stop(1.0f);

}

void set_pp_effector_factor(int id, float f, float f_sp)
{
	CPostprocessAnimator*	pp	= smart_cast<CPostprocessAnimator*>(Actor()->Cameras().GetPPEffector((EEffectorPPType)id));

	if(pp) pp->SetDesiredFactor(f,f_sp);
}

void set_pp_effector_factor2(int id, float f)
{
	CPostprocessAnimator*	pp	= smart_cast<CPostprocessAnimator*>(Actor()->Cameras().GetPPEffector((EEffectorPPType)id));

	if(pp) pp->SetCurrentFactor(f);
}

#include "relation_registry.h"

int g_community_goodwill(LPCSTR _community, int _entity_id)
 {
	 CHARACTER_COMMUNITY c;
	 c.set					(_community);

 	return RELATION_REGISTRY().GetCommunityGoodwill(c.index(), u16(_entity_id));
 }

void g_set_community_goodwill(LPCSTR _community, int _entity_id, int val)
{
	CHARACTER_COMMUNITY	c;
	c.set					(_community);
	RELATION_REGISTRY().SetCommunityGoodwill(c.index(), u16(_entity_id), val);
}

void g_change_community_goodwill(LPCSTR _community, int _entity_id, int val)
{
	CHARACTER_COMMUNITY	c;
	c.set					(_community);
	RELATION_REGISTRY().ChangeCommunityGoodwill(c.index(), u16(_entity_id), val);
}

int g_get_community_relation( LPCSTR comm_from, LPCSTR comm_to )
{
	CHARACTER_COMMUNITY	community_from;
	community_from.set( comm_from );
	CHARACTER_COMMUNITY	community_to;
	community_to.set( comm_to );

	return RELATION_REGISTRY().GetCommunityRelation( community_from.index(), community_to.index() );
}

void g_set_community_relation( LPCSTR comm_from, LPCSTR comm_to, int value )
{
	CHARACTER_COMMUNITY	community_from;
	community_from.set( comm_from );
	CHARACTER_COMMUNITY	community_to;
	community_to.set( comm_to );

	RELATION_REGISTRY().SetCommunityRelation( community_from.index(), community_to.index(), value );
}

int g_get_general_goodwill_between ( u16 from, u16 to)
{
	CHARACTER_GOODWILL presonal_goodwill		= RELATION_REGISTRY().GetGoodwill(from, to); VERIFY(presonal_goodwill != NO_GOODWILL);

	CSE_ALifeTraderAbstract* from_obj	= smart_cast<CSE_ALifeTraderAbstract*>(ai().alife().objects().object(from));
	CSE_ALifeTraderAbstract* to_obj		= smart_cast<CSE_ALifeTraderAbstract*>(ai().alife().objects().object(to));

	if (!from_obj||!to_obj){
		ai().script_engine().script_log		(ScriptStorage::eLuaMessageTypeError,"RELATION_REGISTRY::get_general_goodwill_between  : cannot convert obj to CSE_ALifeTraderAbstract!");
		return (0);
	}	
	CHARACTER_GOODWILL community_to_obj_goodwill		= RELATION_REGISTRY().GetCommunityGoodwill	(from_obj->Community(), to					);
	CHARACTER_GOODWILL community_to_community_goodwill	= RELATION_REGISTRY().GetObjectCommunityRelation(
		from, from_obj->Community(), to, to_obj->Community());
	
	return presonal_goodwill + community_to_obj_goodwill + community_to_community_goodwill;
}

u32 vertex_id	(Fvector position)
{
	return	(ai().level_graph().vertex_id(position));
}

u32 render_get_dx_level()
{
	return ::Render->get_dx_level();
}

CUISequencer* g_tutorial = nullptr;
CUISequencer* g_tutorial2 = nullptr;

void start_tutorial(LPCSTR name)
{
	if (load_screen_renderer.IsActive()) {
		return;
	}

	if(g_tutorial){
		VERIFY				(!g_tutorial2);
		g_tutorial2			= g_tutorial;
	};

	g_tutorial							= new CUISequencer();
	g_tutorial->Start					(name);
	if(g_tutorial2)
		g_tutorial->m_pStoredInputReceiver = g_tutorial2->m_pStoredInputReceiver;

}

void stop_tutorial()
{
	if(g_tutorial)
		g_tutorial->Stop();	
}

LPCSTR tutorial_name()
{
	if (g_tutorial)
		return g_tutorial->m_name;
	return "invalid";
}

LPCSTR translate_string(LPCSTR str)
{
	return *g_pStringTable->translate(str);
}

bool has_active_tutotial()
{
	return (g_tutorial!=nullptr);
}

bool valid_vertex_id(u32 level_vertex_id) {
	return ai().level_graph().valid_vertex_id(level_vertex_id);
}

bool is_accessible_vertex_id(u32 level_vertex_id) {
	return ai().level_graph().is_accessible(level_vertex_id);
}

void disable_vertex(u32 vertex_id) {
	ai().level_graph().set_mask(vertex_id);
}

void enable_vertex(u32 vertex_id) {
	ai().level_graph().clear_mask(vertex_id);
}

bool is_dedicated()
{
	return g_dedicated_server;
}

//ability to update level netpacket
void g_send(NET_Packet& P, bool bReliable = 0, bool bSequential = 1, bool bHighPriority = 0, bool bSendImmediately = 0)
{
	Level().Send(P, net_flags(bReliable, bSequential, bHighPriority, bSendImmediately));
}

void g_send2(NET_Packet& P, bool bReliable = 0)
{
	Level().Send(P, net_flags(bReliable, 1, 0, 0));
}


void u_event_gen(NET_Packet& P, u32 _event, u32 _dest)
{
	CGameObject::u_EventGen(P, _event, _dest);
}

void u_event_send(NET_Packet& P)
{
	CGameObject::u_EventSend(P);
}

//can spawn entities like bolts, phantoms, ammo, etc. which normally crash when using alife():create()
void spawn_section(LPCSTR sSection, Fvector3 vPosition, u32 LevelVertexID, u16 ParentID, bool bReturnItem = false)
{
	Level().spawn_item(sSection, vPosition, LevelVertexID, ParentID, bReturnItem);
}

#include "HUDManager.h"
//ability to get the target game_object at crosshair
CScriptGameObject* g_get_target_obj()
{
	collide::rq_result& RQ = HUD().GetCurrentRayQuery();
	if (RQ.O)
	{
		CGameObject* game_object = static_cast<CGameObject*>(RQ.O);
		if (game_object)
			return game_object->lua_game_object();
	}
	return (0);
}

float g_get_target_dist()
{
	collide::rq_result& RQ = HUD().GetCurrentRayQuery();
	if (RQ.range)
		return RQ.range;
	return (0);
}

u32 g_get_target_element()
{
	collide::rq_result& RQ = HUD().GetCurrentRayQuery();
	if (RQ.element)
	{
		return RQ.element;
	}
	return (0);
}

u8 get_active_cam()
{
	CObject* current_entity = Level().CurrentViewEntity();
	if (CActor* actor = current_entity != nullptr ? current_entity->cast_actor() : nullptr)
	{
		return (u8)actor->active_cam();
	}

	return 255;
}

void LevelPressAction(EGameActions cmd)
{
	Level().IR_OnKeyboardPress(cmd);
}

void LevelReleaseAction(EGameActions cmd)
{
	Level().IR_OnKeyboardRelease(cmd);
}

void LevelHoldAction(EGameActions cmd)
{
	Level().IR_OnKeyboardHold(cmd);
}

bool valid_vertex(u32 level_vertex_id)
{
	return ai().level_graph().valid_vertex_id(level_vertex_id);
}

xrTime get_start_time()
{
	return (xrTime(Level().GetStartGameTime()));
}

CScriptGameObject* get_view_entity_script()
{
	CObject* current_entity = Level().CurrentViewEntity();
	if (CGameObject* pGameObject = current_entity != nullptr ? current_entity->cast_game_object() : nullptr)
	{
		return pGameObject->lua_game_object();
	}

	return 0;
}

void set_view_entity_script(CScriptGameObject* go)
{
	if (CObject* o = &go->object() != nullptr ? go->object().dcast_CObject() : nullptr)
	{
		Level().SetViewEntity(o);
	}
}

void set_active_cam(u8 mode)
{
	CObject* current_entity = Level().CurrentViewEntity();
	CActor* actor = current_entity != nullptr ? current_entity->cast_actor() : nullptr;
	if (actor != nullptr && mode <= ACTOR_DEFS::EActorCameras::eacMaxCam)
	{
		actor->cam_Set((ACTOR_DEFS::EActorCameras)mode);
	}
}

namespace level_nearest
{
	xr_vector<CObject*> ObjectList;
	void Set(float Radius, const Fvector& Pos)
	{
		ObjectList.clear();
		g_pGameLevel->ObjectSpace.GetNearest(ObjectList, Pos, Radius, nullptr);
	}

	u32 Size()
	{
		return (u32)ObjectList.size();
	}

	CScriptGameObject* Get(int Idx)
	{
		if (Idx > (int)ObjectList.size())
		{
			return 0;
		}

		CGameObject* pObj = ObjectList[Idx]->cast_game_object();
		return pObj->lua_game_object();
	}
}

void patrol_path_add(LPCSTR patrol_path, CPatrolPath* path)
{
	ai().patrol_paths_raw().add_path(shared_str(patrol_path), path);
}

void patrol_path_remove(LPCSTR patrol_path)
{
	ai().patrol_paths_raw().remove_path(shared_str(patrol_path));
}

void ReloadLanguage(const char* lang)
{
	g_pStringTable->ReloadLanguage(lang);
}

void RefreshNames()
{
	if (g_pGameLevel == nullptr)
		return;

	Level().m_upgrade_manager->RefreshTranslations();

	for (auto& [id, pointer] : ai().alife().objects().objects())
	{
		const auto obj = g_pGameLevel->Objects.net_Find(id);
		if (obj != nullptr)
		{
			auto* owner = obj->cast_inventory_item();
			if (owner)
			{
				owner->RefreshTranslations();
				continue;
			}
		}

		auto trader = pointer->cast_trader_abstract();
		if (trader == nullptr)
		{
			continue;
		}

		trader->m_character_name = TranslateName(trader->m_character_name_raw.c_str());

		if (obj != nullptr)
		{
			CInventoryOwner* owner = obj->cast_inventory_owner();
			if (owner)
			{
				owner->RefreshNamesNPC();
			}
		}
	}
}

bool IsUIShown()
{
	return CurrentGameUI()->GameIndicatorsShown();
}

bool IndicatorsShown()
{
	if (!IsUIShown())
	{
		return false;
	}

	CActor* actor = Level().CurrentControlEntity() != nullptr ? Level().CurrentControlEntity()->cast_actor() : nullptr;
	if (actor == nullptr)
	{
		return false;
	}

	PIItem active_item = actor->inventory().ActiveItem();

	if (active_item == nullptr)
	{
		return false;
	}

	CWeapon* wpn = active_item->cast_weapon();
	if (wpn == nullptr)
	{
		return true;
	}
	
	if (wpn->IsUIForceHiding())
	{
		return false;
	}
	else if (wpn->IsUIForceUnhiding())
	{
		return true;
	}
	else if (wpn->IsGrenadeMode())
	{
		return true;
	}

	if (wpn->IsZoomed() && (wpn->get_ScopeStatus() == 1 || (wpn->get_ScopeStatus() == 2 && wpn->IsScopeAttached())))
	{
		return false;
	}

	return true;
}

bool InventoryShown()
{
	return CurrentGameUI()->ActorMenu().IsShown();
}

bool ElectronicsBreak()
{
	if (CActor* actor = Level().CurrentControlEntity() != nullptr ? Level().CurrentControlEntity()->cast_actor() : nullptr)
	{
		return actor->ElectronicsProblemsInc();
	}

	return false;
}

bool IsPickupMode()
{
	if (CActor* actor = Level().CurrentControlEntity() != nullptr ? Level().CurrentControlEntity()->cast_actor() : nullptr)
	{
		return actor->GetPickupManager()->GetPickupMode();
	}

	return false;
}

bool IsActorBurned()
{
	return false;
}

bool IsElectronicsRestore()
{
	if (CActor* actor = Level().CurrentControlEntity() != nullptr ? Level().CurrentControlEntity()->cast_actor() : nullptr)
	{
		return actor->ElectronicsProblemsDec();
	}

	return false;
}

bool ElectronicsReset()
{
	if (CActor* actor = Level().CurrentControlEntity() != nullptr ? Level().CurrentControlEntity()->cast_actor() : nullptr)
	{
		actor->ResetElectronicsProblems();
		return true;
	}

	return false;
}

bool IsElectronicsApply()
{
	if (CActor* actor = Level().CurrentControlEntity() != nullptr ? Level().CurrentControlEntity()->cast_actor() : nullptr)
	{
		return actor->ElectronicsProblemsImmediateApply();
	}

	return false;
}

int GetParameterUpgradedInt()
{
	return 0;
}

int ValidSavedGameInt(int number, const char* name)
{
	return 1;
}

bool IsTacticalHud()
{
	if (CActor* actor = Level().CurrentControlEntity() != nullptr ? Level().CurrentControlEntity()->cast_actor() : nullptr)
	{
		if (CHelmet* helmet = actor->GetHelmet())
		{
			return helmet->m_fShowNearestEnemiesDistance > 0.0f;
		}
	}

	return false;
}

CScriptGameObject* get_object_by_client(u32 clientID)
{
	xrClientData* xrCData = Level().Server->ID_to_client(clientID);
	if (!xrCData || !xrCData->owner)
	{
		return 0;
	}

	CObject* net_finded = Level().Objects.net_Find(xrCData->owner->ID);

	CGameObject* pGameObject = net_finded != nullptr ? net_finded->cast_game_object() : nullptr;
	if (!pGameObject)
	{
		return 0;
	}

	return pGameObject->lua_game_object();
}

int get_local_player_id()
{
	return Game().local_player->GameID;
}

int get_g_actor_id()
{
	if (!Actor())
		return -1;

	return Actor()->ID();
}

void send_script_event_to_client(u32 cleintId, NET_Packet& P)
{
	R_ASSERT2(OnServer(), "Avaliable only on server");
	Level().Server->SendTo(ClientID(cleintId), P, net_flags(TRUE, TRUE));
}

void send_script_event_broadcast(NET_Packet& P)
{
	R_ASSERT2(OnServer(), "Avaliable only on server");
	Level().Server->SendBroadcast(BroadcastCID, P, net_flags(TRUE, TRUE));
}

ScriptEvent* get_front_server_event()
{
	return Level().Server->GetFrontServerScriptEvent();
}
void pop_front_server_event()
{
	Level().Server->PopFrontServerScriptEvent();
}

ScriptEvent* get_last_server_event()
{
	return Level().Server->GetLastServerScriptEvent();
}

void pop_last_server_event()
{
	Level().Server->PopLastServerScriptEvent();
}

u32 get_size_server_events()
{
	return Level().Server->GetSizeServerScriptEvent();
}

void send_script_event_to_server(NET_Packet& P)
{
	Level().Send(P, net_flags(TRUE, TRUE));
}

NET_Packet* get_last_client_event()
{
	return Level().GetLastClientScriptEvent();
}

void pop_last_client_event()
{
	Level().PopLastClientScriptEvent();
}

u32 get_size_client_events()
{
	return Level().GetSizeClientScriptEvent();
}

u32 get_build_id()
{
	return Core.BuildId;
}

extern ENGINE_API float psHUD_FOV;

Fvector2 World2Ui(Fvector pos, bool hud)
{
	Fmatrix world = {}, res = {};
	world.identity();
	world.c = pos;

	if (hud)
	{
		Fmatrix fp ={};
		Fmatrix ft = {};
		Fmatrix fv = {};
		fv.build_camera_dir(Device.vCameraPosition, Device.vCameraDirection, Device.vCameraTop);
		fp.build_projection(
			deg2rad(psHUD_FOV * Device.fFOV),
			Device.fASPECT, RDEVICE.fViewportNear,
			g_pGamePersistent->Environment().CurrentEnv->far_plane);

		ft.mul(fp, fv);
		res.mul(ft, world);
	}
	else
	{
		res.mul(Device.mFullTransform, world);
	}

	Fvector4 vRes = {};
	vRes.w = res._44;
	vRes.x = res._41 / vRes.w;
	vRes.y = res._42 / vRes.w;
	vRes.z = res._43 / vRes.w;

	if (vRes.z < 0 || vRes.w < 0) return { -9999,0 };
	if (abs(vRes.x) > 1.f || abs(vRes.y) > 1.f) return { -9999,0 };

	float x = (1.f + vRes.x) / 2.f * Device.TargetWidth;
	float y = (1.f - vRes.y) / 2.f * Device.TargetHeight;

	float widthFk = Device.TargetWidth / UI_BASE_WIDTH;
	float heightFk = Device.TargetHeight / UI_BASE_HEIGHT;

	x /= widthFk;
	y /= heightFk;

	return { x, y };
}

void jump_level(const Fvector& m_position, u32 m_level_vertex_id, GameGraph::_GRAPH_ID m_game_vertex_id, const Fvector& m_angles)
{
	NET_Packet p;
	p.w_begin(M_CHANGE_LEVEL);
	p.w(&m_game_vertex_id, sizeof(m_game_vertex_id));
	p.w(&m_level_vertex_id, sizeof(m_level_vertex_id));
	p.w_vec3(m_position);
	p.w_vec3(m_angles);
	Level().Send(p, net_flags(TRUE));
}

void CallGameOver()
{
	CurrentGameUI()->HideShownDialogs();
	start_tutorial("game_over");
}

float get_fog_distance()
{
	auto CurrEnv = g_pGamePersistent->Environment().CurrentEnv;
	if (CurrEnv != nullptr)
	{
		return CurrEnv->fog_distance;
	}

	return 400.0f;
}

void spawn_anomaly(LPCSTR str, int level_vertex_id, const Fvector& position, float rad)
{
	VERIFY(!physics_world()->Processing());
	string128 tmp;
	VERIFY3(3 == _GetItemCount(str), "Bad record format in artefact_spawn_zones", str);
	float zone_radius = (float)atof(_GetItem(str, 1, tmp));
	LPCSTR zone_sect = _GetItem(str, 0, tmp);

	CSE_Abstract* object = Level().spawn_item(zone_sect,
		position,
		level_vertex_id,
		0xffff,
		true
	);
	CSE_ALifeAnomalousZone* AlifeZone = smart_cast<CSE_ALifeAnomalousZone*>(object);
	VERIFY(AlifeZone);
	CShapeData::shape_def		_shape;
	_shape.data.sphere.P.set(0.0f, 0.0f, 0.0f);
	_shape.data.sphere.R = rad;
	_shape.type = CShapeData::cfSphere;
	AlifeZone->assign_shapes(&_shape, 1);
	AlifeZone->m_owner_id = 0;
	AlifeZone->m_space_restrictor_type = RestrictionSpace::eRestrictorTypeNone;

	NET_Packet					P;
	object->Spawn_Write(P, TRUE);
	Level().Send(P, net_flags(TRUE));
	F_entity_Destroy(object);
}

void set_time_factor_single(float value) // FNAS
{
	Level().SetGameTimeFactor(value);
}

LPCSTR GetActorMaterialPairName()
{
	u16 mtl_idx = Actor() ? Actor()->material().last_material_idx() : GAMEMTL_NONE_IDX;
	if (mtl_idx != GAMEMTL_NONE_IDX)
	{
		SGameMtl* mtl = GMLib.GetMaterialByIdx(mtl_idx);
		return (mtl) ? mtl->m_Name.c_str() : "";
	}
	else
	{
		return "";
	}
}

#pragma optimize("s",on)
// COP_ENGINE_PATCH: COP-ENG-329 - scoped to the live character controller.
static bool set_scene_occupant(CScriptGameObject* object, bool occupied)
{
	if (!object || !g_pGameLevel || !physics_world() || physics_world()->Processing() || !IsGameTypeSingleCompatible())
		return false;
	auto* npc = object->object().cast_stalker();
	if (!npc || !npc->g_Alive() || !npc->character_physics_support())
		return false;
	auto* movement = npc->character_physics_support()->movement();
	if (!movement || !movement->CharacterExist())
		return false;
	if (!occupied && !P_IsSceneOccupant(movement->PHCharacter()))
		return true;
	P_SetSceneOccupant(movement->PHCharacter(), occupied);
	movement->SetNonInteractive(occupied || npc->animation_movement_controlled());
	return true;
}

static bool set_static_mask(LPCSTR name, bool hidden)
{
	return g_pGameLevel && physics_world() && !physics_world()->Processing() && StaticMask::set(name, hidden);
}

void CLevel::script_register(lua_State *L)
{
    ScriptEditorSupport::Register(L);
	class_<CEnvDescriptor>("CEnvDescriptor")
		.def_readonly("fog_density",			&CEnvDescriptor::fog_density)
		.def_readonly("far_plane",				&CEnvDescriptor::far_plane),

	class_<CEnvironment>("CEnvironment")
		.def("current",							current_environment);

	module(L,"level")
	[
		// obsolete\deprecated
		def("object_by_id",						get_object_by_id),
#ifdef DEBUG
		def("debug_object",						get_object_by_name),
		def("debug_actor",						tpfGetActor),
		def("check_object",						check_object),
#endif
		def("set_time_factor_single", set_time_factor_single), // FNAS
		def("get_weather",						get_weather),
		def("set_weather",						set_weather),
		def("set_weather_fx",					set_weather_fx),
		def("set_past_weather", set_past_wdesc),
		def("set_next_weather", set_next_wdesc),
		def("get_weather_game_time", get_weather_game_time),
		def("get_past_wdesc_execution_time", get_past_wdesc_execution_time),
		def("get_next_wdesc_execution_time", get_next_wdesc_execution_time),
		def("get_past_weather", get_past_wdesc),
		def("get_next_weather", get_next_wdesc),

		def("get_fog_distance",					get_fog_distance),
		def("GetActorMaterialPairName",			GetActorMaterialPairName),
		def("CallGameOver",						CallGameOver),

		def("start_weather_fx_from_time",		start_weather_fx_from_time),
		def("is_wfx_playing",					is_wfx_playing),
		def("get_wfx_time",						get_wfx_time),
		def("stop_weather_fx",					stop_weather_fx),
		def("coop_report_cover",				coop_report_cover),
		def("coop_cover_state",					coop_cover_state),
		def("coop_broadcast",					coop_broadcast), // COOP
		def("coop_send_host",					coop_send_host), // COOP
		def("coop_add_user_mark",				coop_add_user_mark), // COOP: marks1
		def("coop_set_harmless",					coop_set_harmless), // COOP
		def("coop_rec_count",					coop_rec_count), // COOP: rec3
		def("coop_rec_nick",					coop_rec_nick), // COOP: rec3
		def("coop_rec_get",						coop_rec_get), // COOP: rec3
		def("coop_rec_put",						coop_rec_put), // COOP: rec3
		def("coop_rec_snapshot",				coop_rec_snapshot), // COOP: rec3
		def("coop_rec_clear",					coop_rec_clear), // COOP: rec3
		def("coop_rec_check",					coop_rec_check_lua), // COOP: rec3
		def("coop_rec_slot",					coop_rec_slot), // COOP: rec3
		def("coop_clients_busy",				coop_clients_busy), // COOP: votel1
		def("coop_talk_watch",					coop_talk_watch_lua), // COOP: talk1
		def("coop_talk_watching",				coop_talk_watching_lua), // COOP: talk1
		def("coop_talk_ping",					coop_talk_ping_lua), // COOP: talk1
		def("coop_talk_line",					coop_talk_line_lua), // COOP: talk2
		def("coop_talk_iconed",					coop_talk_iconed_lua), // COOP: talk3
		def("coop_talk_set_host",				coop_talk_set_host_lua), // COOP: talk2
		def("coop_talk_remote",					coop_talk_remote_lua), // COOP: talk4
		def("coop_talk_rline",					coop_talk_rline), // COOP: talk4
		def("coop_talk_rq_clear",				coop_talk_rq_clear), // COOP: talk4
		def("coop_talk_rq_add",					coop_talk_rq_add_lua), // COOP: talk4
		def("coop_talk_rq_done",					coop_talk_rq_done), // COOP: talk4
		def("coop_talk_set_busy",				coop_talk_set_busy_lua), // COOP: talk4
		def("coop_talk_npc_busy",				coop_talk_npc_busy_lua), // COOP: talk4
		def("coop_rtalk_begin",					coop_rtalk_begin_lua), // COOP: talk4
		def("coop_rtalk_begin_as",				coop_rtalk_begin_as_lua), // COOP: talk20
		def("coop_talk_watch_host",				coop_talk_watch_host_lua), // COOP: talk20
		def("coop_rtalk_pick",					coop_rtalk_pick_lua), // COOP: talk4
		def("coop_rtalk_poll",					coop_rtalk_poll_lua), // COOP: talk4
		def("coop_rtalk_end",					coop_rtalk_end_lua), // COOP: talk4
		def("coop_rtalk_busy",					coop_rtalk_busy_lua), // COOP: talk4
		def("coop_talk_riconed",					coop_talk_riconed), // COOP: talk17
		def("coop_item_condition",			coop_item_condition_lua), // COOP: bench1
		def("coop_repair_item",					coop_repair_item_lua), // COOP: talk17
		def("coop_repair_refresh",				coop_repair_refresh_lua), // COOP: talk17
		def("coop_upgrade_install",			coop_upgrade_install_lua), // COOP: bunkB2u-def
		def("coop_upgrade_list",			coop_upgrade_list_lua),
		def("coop_upgrade_apply",			coop_upgrade_apply_lua),
		def("coop_host_talk_npc",				coop_host_talk_npc_lua), // COOP: talkhint1
		def("coop_trade_info",					coop_trade_info_lua), // COOP: talk12
		def("coop_trade_apply",					coop_trade_apply_lua), // COOP: talk12
		def("coop_tasks_dump",					coop_tasks_dump), // COOP: talk2
		def("coop_give_item",					coop_give_item), // COOP: talk1
		def("coop_med_apply",					coop_med_apply), // COOP: med1
		def("coop_med_apply_remote",			coop_med_apply_remote), // COOP: med5
		def("coop_med_consume",				coop_med_consume), // COOP: med1
		def("coop_set_health_floor",			coop_set_health_floor), // COOP: floor1
		def("coop_active_task_id",			coop_active_task_id_lua), // COOP: tpq1
		def("coop_task_target",				coop_task_target_lua), // COOP: tpq1
		def("coop_ground_point",				coop_ground_point_lua), // COOP: tpq1
		def("coop_is_down",					coop_is_down), // COOP: down2
		def("coop_revive",					coop_revive), // COOP: down2
		def("coop_help",					coop_help), // COOP: down9
		def("coop_is_helping",				coop_is_helping), // COOP: down9
		def("coop_item_to_ruck",				coop_item_to_ruck), // COOP: swap1
		def("coop_max_carry",					coop_max_carry), // COOP: swap3
		def("coop_swap_open",					coop_swap_open), // COOP: swap5
		def("coop_swap_close",					coop_swap_close), // COOP: swap5
		def("coop_swap_view",					coop_swap_view), // COOP: swap5
		def("coop_swap_clear",					coop_swap_clear), // COOP: swap5
		def("coop_swap_is_open",				coop_swap_is_open), // COOP: swap5
		def("coop_world_infos_get",				coop_world_infos_get_lua), // COOP: worldinfo1
		def("coop_world_infos_put",				coop_world_infos_put_lua), // COOP: worldinfo1
		def("coop_corpses_get",					coop_corpses_get_lua), // COOP: corpse2
		def("coop_corpses_put",					coop_corpses_put_lua), // COOP: corpse2
		def("coop_down_get",						coop_down_mem_get), // COOP: down5
		def("coop_down_put",						coop_down_mem_put), // COOP: down5

		def("environment",						environment),
		
		def("set_time_factor",					set_time_factor),
		def("get_time_factor",					get_time_factor),

		def("set_global_time_factor", &set_global_time_factor),
		def("coop_set_local_time_factor", &coop_set_local_time_factor), // COOP: sleep2
		def("get_global_time_factor", &get_global_time_factor),
		def("coop_eat_approved", &coop_eat_approved), // COOP: sleep3
        // COP_ENGINE_PATCH: COP-ENG-185 - transient, validated absolute camera.
        def("pf_sleep_camera_set", &cop_sleep::set),
        def("pf_sleep_camera_clear", &cop_sleep::clear),
        def("pf_sleep_camera_active", &cop_sleep::active),

		def("set_game_difficulty",				set_game_difficulty),
		def("get_game_difficulty",				get_game_difficulty),
		
		def("get_time_days",					get_time_days),
		def("get_time_hours",					get_time_hours),
		def("get_time_minutes",					get_time_minutes),
		def("change_game_time",					change_game_time),

		def("high_cover_in_direction",			high_cover_in_direction),
		def("low_cover_in_direction",			low_cover_in_direction),
		def("vertex_in_direction",				vertex_in_direction),
		def("rain_factor",						rain_factor),
		def("patrol_path_exists",				patrol_path_exists),
		def("vertex_position",					vertex_position),
		def("set_scene_occupant", &set_scene_occupant),
		def("set_static_mask", &set_static_mask),
		def("static_mask_hidden", &StaticMask::hidden),
		def("name",								get_name),
		def("prefetch_sound",					prefetch_sound),

		def("client_spawn_manager",				get_client_spawn_manager),

		def("map_add_object_spot_ser",			map_add_object_spot_ser),
		def("map_add_object_spot",				map_add_object_spot),
//-		def("map_add_object_spot_complex",		map_add_object_spot_complex),
		def("map_remove_object_spot",			map_remove_object_spot),
		def("map_has_object_spot",				map_has_object_spot),
		def("map_add_user_spot",				coop_map_add_user_spot),   // COOP: a map mark by coordinates (a client has no A-Life)
		def("map_remove_user_spot",			coop_map_remove_user_spot),
		def("map_has_user_spot",				coop_map_has_user_spot),
		def("map_change_spot_hint",				map_change_spot_hint),
		def("map_manager",						get_map_manager),

		def("start_stop_menu", start_stop_menu),
		def("add_dialog_to_render",				add_dialog_to_render),
		def("remove_dialog_to_render",			remove_dialog_to_render),
		def("main_input_receiver",				main_input_receiver), // for compatibility
		def("hide_indicators",					hide_indicators),
		def("hide_indicators_safe",				hide_indicators_safe),

		def("show_indicators",					show_indicators),
		def("show_weapon",						show_weapon),
		def("add_call",							((void (*) (const luabind::functor<bool> &,const luabind::functor<void> &)) &add_call)),
		def("add_call",							((void (*) (const luabind::object &,const luabind::functor<bool> &,const luabind::functor<void> &)) &add_call)),
		def("add_call",							((void (*) (const luabind::object &, LPCSTR, LPCSTR)) &add_call)),
		def("remove_call",						((void (*) (const luabind::functor<bool> &,const luabind::functor<void> &)) &remove_call)),
		def("remove_call",						((void (*) (const luabind::object &,const luabind::functor<bool> &,const luabind::functor<void> &)) &remove_call)),
		def("remove_call",						((void (*) (const luabind::object &, LPCSTR, LPCSTR)) &remove_call)),
		def("remove_calls_for_object",			remove_calls_for_object),
		def("present",							is_level_present),
		def("disable_input",					disable_input),
		def("enable_input",						enable_input),
		def("spawn_phantom",					spawn_phantom),

		def("get_bounding_volume",				get_bounding_volume),

		def("iterate_sounds",					&iterate_sounds1),
		def("iterate_sounds",					&iterate_sounds2),
		def("physics_world",					&physics_world_scripted),
		def("get_snd_volume",					&get_snd_volume),
		def("set_snd_volume",					&set_snd_volume),
		def("add_cam_effector",					&add_cam_effector),
		def("add_cam_effector2",				&add_cam_effector2),
		def("add_cam_effector2",				&add_cam_effector_without_fov),
		def("remove_cam_effector",				&remove_cam_effector),
		def("add_pp_effector",					&add_pp_effector),
		def("set_pp_effector_factor",			&set_pp_effector_factor),
		def("set_pp_effector_factor",			&set_pp_effector_factor2),
		def("remove_pp_effector",				&remove_pp_effector),
		def("get_compass_direction",			&get_compass_direction),

		def("add_complex_effector",				&add_complex_effector),
		def("remove_complex_effector",			&remove_complex_effector),
		
		def("valid_vertex_id", valid_vertex_id),
		def("is_accessible_vertex_id", is_accessible_vertex_id),
		def("disable_vertex", disable_vertex),
		def("enable_vertex", enable_vertex),
		def("vertex_id",						&vertex_id),

		def("game_id", &GameID),

		def("block_action", &block_action_script),
		def("is_block_action", &is_block_action_script),
		def("unblock_action", &unblock_action_script),
		def("press_action", &press_action_script),
		def("hold_action", &hold_action_script),
		def("release_action", &release_action_script),
		def("lock_actor", &LockActorWithCameraRotation_script),
		def("unlock_actor", &UnLockActor_script),

		def("patrol_path_add", &patrol_path_add),
		def("patrol_path_remove", &patrol_path_remove),
		def("u_event_gen", &u_event_gen), //Send events via packet
		def("u_event_send", &u_event_send),
		def("send", &g_send), //allow the ability to send netpacket to level
		def("send", &g_send2), //allow the ability to send netpacket to level
		def("get_target_obj", &g_get_target_obj), //intentionally named to what is in xray extensions
		def("get_target_dist", &g_get_target_dist),
		def("press_action", &LevelPressAction),
		def("release_action", &LevelReleaseAction),
		def("hold_action", &LevelHoldAction),
		def("get_target_element", &g_get_target_element), //Can get bone cursor is targetting
		def("get_view_entity", &get_view_entity_script),
		def("set_view_entity", &set_view_entity_script),
		def("spawn_item", &spawn_section),
		def("get_active_cam", &get_active_cam),
		def("set_active_cam", &set_active_cam),
		def("get_start_time", &get_start_time), 
		def("spawn_anomaly", &spawn_anomaly),
		def("valid_vertex", &valid_vertex),
		def("is_ui_shown", &IsUIShown),
		def("is_actor_burned", &IsActorBurned),
		def("indicators_shown", &IndicatorsShown),
		def("inventory_shown", &InventoryShown),
		def("pickup_mode", &IsPickupMode),
		// TODO Guns: Drombeys to all: not impl
		def("electronics_break", &ElectronicsBreak),
		def("electronics_restore", &IsElectronicsRestore),
		def("electronics_reset", &ElectronicsReset),
		def("electronics_apply", &IsElectronicsApply),
		def("get_parameter_upgraded_int", &GetParameterUpgradedInt),
		def("valid_saved_game_int", &ValidSavedGameInt),
		def("is_tactical_hud", &IsTacticalHud),

		// new for fmp
		def("get_object_by_client", &get_object_by_client),
		def("get_local_player_id", &get_local_player_id),
		def("get_g_actor_id", &get_g_actor_id)
	],
	
	module(L,"nearest")
	[
		def("set",						&level_nearest::Set),
		def("size",						&level_nearest::Size),
		def("get",						&level_nearest::Get)
	];

	module(L, "player_hud")
	[
		def("show_legs", &show_legs),
		def("get_watch_pose", &get_watch_pose), // COP_ENGINE_PATCH: COP-ENG-176
		def("set_watch_pose", &set_watch_pose),
		def("set_watch_visible", &set_watch_visible) // COP_ENGINE_PATCH: COP-ENG-180
	];

	module(L, "actor_stats")
	[
		def("add_points", &add_actor_points),
		def("add_points_str", &add_actor_points_str),
		def("get_points", &get_actor_points)
	];
	module(L)
	[
	   class_<CRayPick>("ray_pick")
	   .def(								constructor<>())
	   .def(								constructor<Fvector&, Fvector&, float, collide::rq_target, CScriptGameObject*>())
	   .def("set_position",					&CRayPick::set_position)
	   .def("set_direction",				&CRayPick::set_direction)
	   .def("set_range",					&CRayPick::set_range)
	   .def("set_flags",					&CRayPick::set_flags)
	   .def("set_ignore_object",			&CRayPick::set_ignore_object)
	   .def("query",						&CRayPick::query)
	   .def("get_result",					&CRayPick::get_result)
	   .def("get_object",					&CRayPick::get_object)
	   .def("get_distance",					&CRayPick::get_distance)
	   .def("get_element",					&CRayPick::get_element)	
	   .def("get_material",					&CRayPick::get_material),
    class_<script_rq_result>("rq_result")
      .def_readonly("object",			&script_rq_result::O)
      .def_readonly("range",			&script_rq_result::range)
      .def_readonly("element",		&script_rq_result::element)
      .def(								constructor<>()), 	
    class_<enum_exporter<collide::rq_target> >("rq_target")
      .enum_("targets")
    [
      value("rqtNone",						int(collide::rqtNone)),
      value("rqtObject",						int(collide::rqtObject)),
      value("rqtStatic",						int(collide::rqtStatic)),
      value("rqtShape",						int(collide::rqtShape)),
      value("rqtObstacle",					int(collide::rqtObstacle)),
      value("rqtBoth",						int(collide::rqtBoth)),
      value("rqtDyn",							int(collide::rqtDyn))
    ]
	];  

	module(L)
	[
		def("command_line",						&command_line),
		def("set_watch_shader_param", &set_watch_shader_param), // COP_ENGINE_PATCH: COP-ENG-172
		def("IsGameTypeSingle",					&IsGameTypeSingle),
		def("IsDynamicMusic",					&IsDynamicMusic),
		def("render_get_dx_level",				&render_get_dx_level),
		def("IsImportantSave",					&IsImportantSave),
		def("IsDedicated",						&is_dedicated),
		def("OnClient",							&OnClient),
		def("OnServer",							&OnServer),
		def("EngineBuildId", &get_build_id)
	];

	module(L,"relation_registry")
	[
		def("community_goodwill",				&g_community_goodwill),
		def("set_community_goodwill",			&g_set_community_goodwill),
		def("change_community_goodwill",		&g_change_community_goodwill),
		
		def("community_relation",				&g_get_community_relation),
		def("set_community_relation",			&g_set_community_relation),
		def("get_general_goodwill_between",		&g_get_general_goodwill_between)
	];
	
	module(L, "script_events")
	[
		def("send_to_server", &send_script_event_to_server),
		def("send_to_client", &send_script_event_to_client),
		def("send_broadcast", &send_script_event_broadcast),

		def("get_last_client_event", &get_last_client_event),
		def("pop_last_client_event", &pop_last_client_event),
		def("get_size_client_events", &get_size_client_events),

		def("get_last_server_event", &get_last_server_event),
		def("pop_last_server_event", &pop_last_server_event),
		def("get_front_server_event", &get_front_server_event),
		def("pop_front_server_event", &pop_front_server_event),
		def("get_size_server_events", &get_size_server_events)
	];

	luabind::object script_events = luabind::get_globals(L)["script_events"];
	script_events["M_SCRIPT_EVENT"] = M_SCRIPT_EVENT;

	module(L,"game")
	[
		class_< xrTime >("CTime")
			.enum_("date_format")
			[
				value("DateToDay",		int(InventoryUtilities::edpDateToDay)),
				value("DateToMonth",	int(InventoryUtilities::edpDateToMonth)),
				value("DateToYear",		int(InventoryUtilities::edpDateToYear))
			]
			.enum_("time_format")
			[
				value("TimeToHours",	int(InventoryUtilities::etpTimeToHours)),
				value("TimeToMinutes",	int(InventoryUtilities::etpTimeToMinutes)),
				value("TimeToSeconds",	int(InventoryUtilities::etpTimeToSeconds)),
				value("TimeToMilisecs",	int(InventoryUtilities::etpTimeToMilisecs))
			]
			.def(						constructor<>()				)
			.def(						constructor<const xrTime&>())
			.def(const_self <			xrTime()					)
			.def(const_self <=			xrTime()					)
			.def(const_self >			xrTime()					)
			.def(const_self >=			xrTime()					)
			.def(const_self ==			xrTime()					)
			.def(self +					xrTime()					)
			.def(self -					xrTime()					)

			.def("diffSec"				,&xrTime::diffSec_script)
			.def("add"					,&xrTime::add_script)
			.def("sub"					,&xrTime::sub_script)

			.def("save"					,&xrTime::Save)
			.def("load"					,&xrTime::Load)

			.def("setHMS"				,&xrTime::setHMS)
			.def("setHMSms"				,&xrTime::setHMSms)
			.def("set"					,&xrTime::set)
			.def("get"					,&xrTime::get, out_value<2>() + out_value<3>() + out_value<4>() + out_value<5>() + out_value<6>() + out_value<7>() + out_value<8>())
			.def("dateToString"			,&xrTime::dateToString)
			.def("timeToString"			,&xrTime::timeToString),
			// declarations
			def("time",					get_time),
			def("get_game_time",		get_time_struct),
            def("get_application_session", &game_application_session),
//			def("get_surge_time",	Game::get_surge_time),
//			def("get_object_by_name",Game::get_object_by_name),
		
			def("start_tutorial",		&start_tutorial),
			def("stop_tutorial",		&stop_tutorial),
			def("has_active_tutorial",	&has_active_tutotial),
			def("active_tutorial_name", &tutorial_name),
			def("translate_string",		&translate_string),
			def("reload_language", &ReloadLanguage),
			def("world2ui", &World2Ui),
			def("jump_level", &jump_level)
	];
}
