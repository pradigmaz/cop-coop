////////////////////////////////////////////////////////////////////////////
//	Module 		: alife_storage_manager.cpp
//	Created 	: 25.12.2002
//  Modified 	: 12.05.2004
//	Author		: Dmitriy Iassenev
//	Description : ALife Simulator storage manager
////////////////////////////////////////////////////////////////////////////

#include "StdAfx.h"
#include "alife_storage_manager.h"
#include "alife_simulator_header.h"
#include "alife_time_manager.h"
#include "alife_spawn_registry.h"
#include "alife_object_registry.h"
#include "alife_graph_registry.h"
#include "alife_group_registry.h"
#include "alife_registry_container.h"
#include "xrServer.h"
#include "Level.h"
#include "../xrEngine/x_ray.h"
#include "saved_game_wrapper.h"
#include "../xrEngine/IGame_Persistent.h"
#include "autosave_manager.h"
#include "save_format239.h"
#include "save_pair_transaction.h"
#include "alife_simulator.h" // COOP: needed by coop_save_do (CALifeSimulator::save)
#include "../xrEngine/string_table.h"
#include <filesystem> // COOP: quick5 -- last_write_time of the quick save files

XRCORE_API string_path g_bug_report_file;

using namespace ALife;

extern string_path g_last_saved_game;

CALifeStorageManager::~CALifeStorageManager()
{
}

void CALifeStorageManager::save(LPCSTR save_name_no_check, bool update_name)
{
    // COP_ENGINE_PATCH: COP-ENG-239 - stage the complete pair before replacing a save.
    m_last_save_succeeded = false;
    LPCSTR game_saves_path = FS.get_path("$game_saves$")->m_Path;
    string_path save_name, previous_name;
    strncpy_s(save_name, sizeof(save_name), save_name_no_check, sizeof(save_name)-5-xr_strlen(IXRAY_DEF_SAVE_EXTENSION)-xr_strlen(game_saves_path));
    xr_strcpy(previous_name, m_save_name);
    if (save_name[0]) xr_strconcat(m_save_name, save_name, IXRAY_DEF_SAVE_EXTENSION);
    if (!m_save_name[0]) { Msg("! [SAVE239] No save name"); return; }

    string_path full_name;
    FS.update_path(full_name, "$game_saves$", m_save_name);
    const save_pair239::Paths paths(full_name);
    const auto fail = [&](LPCSTR reason)
    {
        Msg("! [SAVE239] Save cancelled: %s; previous save preserved [%s]", reason, m_save_name);
        xr_strcpy(m_save_name, previous_name);
        FS.rescan_path(game_saves_path, TRUE);
    };
    if (!save_pair239::prepare(paths)) { fail("could not prepare save transaction"); return; }

    // An old Lua module cannot accidentally overwrite the final sidecar: it has
    // no stage_save entry point, so a mixed installation fails before any write.
    luabind::functor<bool> stage_state;
    if (!ai().script_engine().functor("alife_storage_manager.CALifeStorageManager_stage_save", stage_state))
    { fail("save scripts do not support transactional staging"); return; }
    if (!stage_state((LPCSTR)m_save_name)) { fail("could not stage custom save state"); return; }

    CMemoryWriter stream;
    header().save(stream);
    time_manager().save(stream);
    spawns().save(stream);
    if (!objects().save(stream)) { fail("an object exceeds save capacity"); return; }
    registry().save(stream);
    // Retain the original second state capture after server-object serialization.
    if (!stage_state((LPCSTR)m_save_name)) { fail("could not finalize custom save state"); return; }

    const u32 source_count = stream.tell();
    const u32 dest_capacity = rtc_csize(source_count);
    void* dest_data = xr_malloc(dest_capacity);
    const u32 dest_count = (u32)rtc_compress(dest_data, dest_capacity, stream.pointer(), source_count);
    if (!dest_count || dest_count > dest_capacity)
    { xr_free(dest_data); fail("save compression failed"); return; }
    const uint32_t file_header[3] = { save_format239::extended_magic, ALIFE_VERSION, source_count };
    const bool written = save_pair239::Files::write_save(paths.staged_main, file_header, dest_data, dest_count);
    xr_free(dest_data);
    if (!written) { fail("could not write complete staged save"); return; }

    if (!save_pair239::commit(paths, save_pair239::Files::exists(paths.staged_data)))
    { fail("could not commit save pair"); return; }
    FS.rescan_path(game_saves_path, TRUE);
    m_last_save_succeeded = true;
    xr_strcpy(g_last_saved_game, save_name);
    Msg("* Game %s is successfully saved to file '%s' [SAVE239 capacity=%u]", m_save_name, full_name, NET_PacketSizeLimit - 1);
    luabind::functor<void> after_save;
    if (ai().script_engine().functor("alife_storage_manager.CALifeStorageManager_after_save", after_save))
        after_save((LPCSTR)m_save_name);
    if (!update_name) xr_strcpy(m_save_name, previous_name);
}

void CALifeStorageManager::load(void* buffer, const u32& buffer_size, LPCSTR file_name)
{
	// So we can get the fname to make our own custom save states
	luabind::functor<void> funct;
	ai().script_engine().functor("alife_storage_manager.CALifeStorageManager_load", funct);
	if (funct)
	{
		funct(file_name);
	}

	IReader source(buffer, buffer_size);
	header().load(source);
	time_manager().load(source);
	spawns().load(source, file_name);
	graph().on_load();
	objects().load(source);

	VERIFY(can_register_objects());
	can_register_objects(false);
	CALifeObjectRegistry::OBJECT_REGISTRY::iterator	B = objects().objects().begin();
	CALifeObjectRegistry::OBJECT_REGISTRY::iterator	E = objects().objects().end();
	CALifeObjectRegistry::OBJECT_REGISTRY::iterator	I;
	for (I = B; I != E; ++I) {
		ALife::_OBJECT_ID id = (*I).second->ID;
		(*I).second->ID = server().PerformIDgen(id);
		VERIFY(id == (*I).second->ID);
		register_object((*I).second, false);
	}

	registry().load(source);

	can_register_objects(true);

	for (I = B; I != E; ++I)
		(*I).second->on_register();

	if (!g_pGameLevel)
		return;

	Level().autosave_manager().on_game_loaded();
}

bool CALifeStorageManager::load(LPCSTR save_name_no_check)
{
	LPCSTR game_saves_path		= FS.get_path("$game_saves$")->m_Path;

	string_path					save_name;
	strncpy_s					(save_name, sizeof(save_name), save_name_no_check, sizeof(save_name)-5-xr_strlen(IXRAY_DEF_SAVE_EXTENSION)-xr_strlen(game_saves_path));

	CTimer timer;
	timer.Start();

	string_path					saveBackup;
	xr_strcpy					(saveBackup,m_save_name);
	if (!save_name[0]) {
		if (!xr_strlen(m_save_name))
		{
			Log("There is no file name specified!");
			return false;
		}
	}
	else
	{
		xr_strconcat(m_save_name, save_name, IXRAY_DEF_SAVE_EXTENSION);
	}

	string_path file_name;
	FS.update_path(file_name, "$game_saves$", m_save_name);

	if (!save_pair239::recover(save_pair239::Paths(file_name))) { Msg("! [SAVE239] Unfinished save could not be rolled back"); return false; }
	FS.rescan_path(game_saves_path, TRUE);

	xr_strcpy(g_last_saved_game, save_name);
	xr_strcpy(g_bug_report_file, file_name);

	xr_strcpy					(g_last_saved_game, save_name);
	xr_strcpy					(g_bug_report_file, file_name);

    IReader* stream = FS.r_open(file_name);
    if (!stream)
    {
        Msg("* Cannot open saved game %s", file_name);
        xr_strcpy(m_save_name, saveBackup);
        return false;
    }

	constexpr pcstr mismatch = "Saved game version mismatch or saved game is corrupted";
	const bool gameSaveIsValid = CSavedGameWrapper::valid_saved_game(*stream);
	VERIFY3(gameSaveIsValid, mismatch, file_name);

	if (!gameSaveIsValid)
	{
		Msg("! %s [%s]", mismatch, file_name);

		xr_strcpy(m_save_name, saveBackup);
		return false;
	}

	string512					temp;
	xr_strconcat(temp, g_pStringTable->translate("st_loading_saved_game").c_str(), " \"", save_name, IXRAY_DEF_SAVE_EXTENSION, "\"");
	g_pGamePersistent->SetLoadStageTitle(temp);
	g_pGamePersistent->LoadTitle();

	unload();
	reload(m_section);

	u32 source_count = stream->r_u32();
	void* source_data = xr_malloc(source_count);
	rtc_decompress(source_data, source_count, stream->pointer(), stream->length() - 3 * sizeof(u32));
	FS.r_close(stream);
	load(source_data, source_count, file_name);
	xr_free(source_data);

	groups().on_after_game_load();

	VERIFY(graph().actor());

	Msg("* Game %s is successfully loaded from file '%s' (%.3fs)", save_name, file_name, timer.GetElapsed_sec());

	return true;
}

void CALifeStorageManager::save(NET_Packet& net_packet)
{
	m_last_save_succeeded = false;
	if (!prepare_objects_for_save()) return;

	shared_str game_name;
	net_packet.r_stringZ(game_name);
	save(*game_name, !!net_packet.r_u8());
}

bool CALifeStorageManager::prepare_objects_for_save()
{
	Level().ClientSend();
	return Level().ClientSave();
}

// COOP: quick5 -- F5 / "save" without a name in a coop game: quick saves rotate through quicksave_1 .. quicksave_N, N = m_iQuickSavesCount (5, the same number as in solo).
// The first free number is taken; when all are taken, the OLDEST file (by modification time) is overwritten. Solo counts 1..5 in memory and starts at [1] again after every launch;
// here the files decide, so a restart of the game never overwrites the newest quick save. name = string64.
extern int m_iQuickSavesCount;
static void coop_quick_slot(LPSTR name)
{
    const int count = m_iQuickSavesCount < 1 ? 1 : (m_iQuickSavesCount > 9 ? 9 : m_iQuickSavesCount);
    int pick = 1;
    bool have_oldest = false;
    std::filesystem::file_time_type oldest{};
    for (int k = 1; k <= count; ++k)
    {
        string64 nm;
        xr_sprintf(nm, "quicksave_%d", k);
        string128 rel;
        xr_strconcat(rel, "coop\\", nm, IXRAY_DEF_SAVE_EXTENSION);
        string_path full;
        FS.update_path(full, "$game_saves$", rel);
#ifdef IXR_WINDOWS
        const std::filesystem::path pth(Platform::ANSI_TO_TCHAR_U8(full));
#else
        const std::filesystem::path pth(full);
#endif
        std::error_code ec;
        const std::filesystem::file_time_type ft = std::filesystem::last_write_time(pth, ec);
        if (ec)
        {
            pick = k; // no such file: a free slot
            break;
        }
        if (!have_oldest || ft < oldest)
        {
            oldest = ft;
            have_oldest = true;
            pick = k;
        }
    }
    string64 res;
    xr_sprintf(res, "quicksave_%d", pick);
    strncpy_s(name, 64, res, _TRUNCATE);
    Msg("* [coop-save] quick save slot: %s", name);
}

// COOP: rec3 -- the coop save. Used by F5 / the Save dialog / "save <name>" on the host (see CCC_ALifeSave) and by the command coop_save.
// Saves the world AND the records of the players (the Lua module coop_saves puts them into the .scop_data) into savedgames\coop\<name>.scop + .scop_data.
// The solo "Continue" save (g_last_saved_game) is left as it was. Returns 0 = this machine is not a coop host with A-Life (nothing done), 1 = saved, -1 = failed.
// out_name (string64) receives the slot name that was used.
extern bool coop_rec_is_host();
extern void coop_rec_set_slot(LPCSTR slot);
extern u32 coop_rec_n();

int coop_save_do(LPCSTR args, LPSTR out_name)
{
    out_name[0] = 0;
    CALifeSimulator* sim = ai().get_alife();
    if (!sim || !coop_rec_is_host())
        return 0;

    // the name: latin letters, digits, '_' and '-' (a space becomes '_'); an empty name is the quick save
    string64 name = {};
    u32 n = 0;
    bool had_text = false;
	// COOP: rec4a2 -- the console text is UTF-8 (seen in the log bytes): a Russian letter is a 2-byte sequence (lead 0xD0 / 0xD1, then 0x80..0xBF). The WHOLE valid
	// sequence is kept, never cut in the middle (rec4a kept only the lead bytes and the files got the names like 'RSRSRS'); a broken sequence is skipped.
	for (LPCSTR p = args; p && *p && n < 40; ++p)
	{
		const u8 c = (u8)*p;
		if (c > ' ')
			had_text = true;
		if ((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '_' || c == '-')
			name[n++] = (char)c;
		else if (c >= 'A' && c <= 'Z')
			name[n++] = (char)(c - 'A' + 'a');
		else if (c == ' ' && n && name[n - 1] != '_')
			name[n++] = '_';
		else if (c >= 0xC2 && c <= 0xF4)
		{
			const u32 len = c >= 0xF0 ? 4u : (c >= 0xE0 ? 3u : 2u);
			bool good = (n + len <= 40);
			for (u32 k = 1; good && k < len; ++k)
				good = (((u8)p[k]) & 0xC0) == 0x80; // a 0 byte (end of the text) is not a continuation byte: the loop stops before reading further
			if (good)
			{
				for (u32 k = 0; k < len; ++k)
					name[n++] = p[k];
				p += len - 1;
			}
		}
	}
    while (n && name[n - 1] == '_')
        name[--n] = 0;
    if (!n)
    {
        if (had_text)
        {
            Msg("! [coop-save] the slot name needs latin letters, digits, _ or - : '%s'", args);
            return -1;
        }
        coop_quick_slot(name); // COOP: quick5 -- quicksave_1 .. quicksave_5 instead of one "quicksave"
        n = (u32)xr_strlen(name);
    }
    strncpy_s(out_name, 64, name, _TRUNCATE);

    string128 rel_noext, rel;
    xr_strconcat(rel_noext, "coop\\", name);
    xr_strconcat(rel, rel_noext, IXRAY_DEF_SAVE_EXTENSION);
    string_path full;
    FS.update_path(full, "$game_saves$", rel);
    VerifyPath(full); // creates savedgames\coop: the save transaction does not create folders

    string_path keep_last;
    xr_strcpy(keep_last, g_last_saved_game);
    coop_rec_set_slot(name);
    Msg("* [coop-save] saving the world and %u player record(s) as '%s' ...", coop_rec_n(), rel_noext);
    NET_Packet P;
    P.w_begin(M_SAVE_GAME);
    P.w_stringZ(rel_noext);
    P.w_u8(0);
    u16 type = 0;
    P.r_begin(type);
    sim->save(P);
    const bool ok = sim->last_save_succeeded();
    coop_rec_set_slot("");
    xr_strcpy(g_last_saved_game, keep_last); // CALifeStorageManager::save made this slot the solo "Continue" save: undo that

    if (!ok)
    {
        Msg("! [coop-save] the save FAILED (see the lines above)");
        return -1;
    }
    string128 file;
    xr_strconcat(file, rel_noext, IXRAY_DEF_SAVE_EXTENSION, "_data");
    string_path full_data;
    FS.update_path(full_data, "$game_saves$", file);
    Msg("* [coop-save] saved: %s (%d bytes) + %s (%d bytes)", full, FS.file_length(full), full_data, FS.file_length(full_data));
    luabind::functor<bool> verify;
    if (ai().script_engine().functor("coop_saves.verify", verify))
        Msg("* [coop-save] read-back check of the file: %s (details in userdata\\logs\\coop_lua.log)", verify((LPCSTR)rel) ? "OK" : "PROBLEM");
    else
        Msg("! [coop-save] the Lua module coop_saves is not loaded: the players are NOT in this save");
    return 1;
}

// COOP: rec4b -- the coop host starts the world from a coop save. The slot is chosen BEFORE the server starts (console command coop_load_slot <name>; the coop menu
// sets it) and is used ONCE by the A-Life simulator constructor (game_sv_mp::Create -> CALifeUpdateManager::coop_load_world). Empty = a new game, as before.
static string128 g_coop_load_slot = { 0 };

// console command coop_load_slot [name]: name = a file of savedgames\coop without folder and extension (as the coop save list shows it); no text = clear
void coop_load_slot_cmd(LPCSTR args)
{
    g_coop_load_slot[0] = 0;
    string128 name = {};
    u32 n = 0;
    for (LPCSTR p = args; p && *p && n + 1 < sizeof(name); ++p)
    {
        const u8 c = (u8)*p;
        if (c == ' ' && !n)
            continue; // leading spaces
        if (c == '\\' || c == '/' || c == ':' || c == '*' || c == '?' || c == '"' || c == '<' || c == '>' || c == '|' || c < ' ')
        {
            Msg("! [coop-load] the slot name must be a plain file name (no folders, no special characters): '%s'", args);
            return;
        }
        name[n++] = (char)c;
    }
    while (n && name[n - 1] == ' ')
        name[--n] = 0;
    if (!n || name[0] == '.')
    {
        Msg("* [coop-load] no slot: the next coop server starts a NEW game");
        return;
    }
    string128 rel;
    xr_strconcat(rel, "coop\\", name);
    if (!CSavedGameWrapper::saved_game_exist(rel))
    {
        Msg("! [coop-load] there is no coop save savedgames\\%s.scop: the next coop server starts a NEW game", rel);
        return;
    }
    xr_strcpy(g_coop_load_slot, name);
    Msg("* [coop-load] the next coop server starts from savedgames\\%s.scop (used once)", rel);
}

// called ONCE by the simulator constructor: true = out_rel is "coop\\<name>" of a usable save (file there, version supported); false = start a new game. The slot is cleared.
bool coop_load_slot_take(LPSTR out_rel, u32 cap)
{
    out_rel[0] = 0;
    if (!g_coop_load_slot[0])
        return false;
    string128 name;
    xr_strcpy(name, g_coop_load_slot);
    g_coop_load_slot[0] = 0;
    string128 rel;
    xr_strconcat(rel, "coop\\", name);
    if (!CSavedGameWrapper::saved_game_exist(rel))
    {
        Msg("! [coop-load] savedgames\\%s.scop is gone: a NEW game starts", rel);
        return false;
    }
    if (!CSavedGameWrapper::valid_saved_game(rel))
    {
        Msg("! [coop-load] savedgames\\%s.scop: version mismatch or the file is corrupted: a NEW game starts", rel);
        return false;
    }
    strncpy_s(out_rel, cap, rel, _TRUNCATE);
    return true;
}

// console command coop_save [name]
void coop_save_cmd(LPCSTR args)
{
    string64 nm;
    if (0 == coop_save_do(args, nm))
        Msg("! [coop-save] only the coop host (with A-Life) can save");
}
