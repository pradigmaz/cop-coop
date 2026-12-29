# apply_coop_patch.ps1
# Applies the NON-ENGINE coop edits to a Chronicles of Pripyat IX-Ray install.
# It contains no files of the mod itself: it only finds lines and edits them.
# ASCII only. Safe to re-run: edits that are already applied are detected and skipped.
# All edits are planned first; if any check fails, NOTHING is written.
#
# Edits:
#   1-3  Esc menu like solo (no startup artwork, 3 hover zones, no duplicate EXIT button)
#   4    F1 item spawner works in a FreeMP session (actor lookup, host-only spawn via
#        the engine command coop_spawn_inv, no alife():create / pstor calls in coop)
#   5    pf_copyright_music.script: no main-menu music in the in-game Esc menu of a coop session
#   6    dynamic_callbacks.lua: each script callback runs under pcall on a client (wristwatch works)
#   7    ui_main_menu.script: coop_solo_alife() so the coop host with A-Life keeps the Exit button
#   8    main menu: COOP button above EXIT (opens the connection window; its files come with the pack)
#   9    pf_dynamic_stashes.script: stashes materialise/discover around EVERY player, map marks and tips go to the clients, box search by a client
#   10   lz_nm_equipment.script: helmet animation waits out the start-kit batch in coop
#   11   lz_new_mechanics.script: a client without alife() runs only the helmet step of the update chain
#   12   se_zones.script: anomaly zones go online/offline by the distance to the nearest living player (engine alife():coop_player_distance_sqr), not to the solo hero
#   13   lz_orders.script (the active copy in ixr_addons\zz_main since dev.132): PERSONAL ORDERS. The board stays one for the world, the accepted orders and the payments
#        are per player (key = player nick); the host runs the actions of a client; a client shows the board the host sends (coop_net handlers: ordreq, ordacc, ordsnap*, ordmsg)
#   14   lz_orders.script: a client delivers an order at a dropbox by the use key (coop_net handler ordput); the host takes the items from the inventory of that client
#        and pays that client after the delay; no host autosave for a delivery of a client; a log line in coop_lua.log
#   15   lz_orders.script: the native task of an accepted order on a client (the host describes it, the client makes it) and the tip of a dropbox on a client
#        (coop_net handler ordtasks; coop_actor.script calls lz_orders.coop_client_update)
#   16   lz_orders.script: the map mark of a dropbox on a client by the coordinates of the point (the engine functions level.map_add_user_spot, map_remove_user_spot,
#        map_has_user_spot in xrGame.dll; with an older DLL there are no marks and nothing breaks). Additive: one block at the end of the file.
#   17   lz_orders.script: that mark is made per order and BOUND TO THE TASK (as on the host); replaces the block of edit 16. Needs GameTask.cpp of the engine (patch_taskmark1).
#   18   lz_nm_beacons.script (the active copy in ixr_addons\zz_main since dev.132): SHARED RADIO BEACONS, step 1: the list of the host is the list of all players (a client sees it in the
#        Direction Finder tab and on the map, renames and destroys a beacon through the host; coop_net handlers bcnlist, bcnmsg, bcnreq, bcnren, bcndel; coop_actor.script calls lz_nm_beacons.coop_client_update).
#        Additive: one block at the end of the file.
#   19   ~pf-travel/pf_travel.script: a client gets a message instead of a script error when it asks for a beacon journey (the group journey is a later step)
#   42   lz_nm_beacons.script, pf_travel.script, pf_travel_vehicle.script: the English texts "Co-op: ..." (a journey is impossible) become ids of strings; the texts are in the pack (zz_pf_coop_messages.xml, rus and eng)
#   43   coop_enc.script (new), coop_actor.script: the encyclopedia of the group is SHARED, an article that opens for one player opens for all (host carries the story; M75a)
#   44   coop_enc.script (replaced), pf_dynamic_stashes.script, pf_story_encounter.script, pf_photographer_notes.script: a find is told to the finders and the players near them, mark of the legendary stash for clients, stash rewards of the PDA games for a client, notes of the photographer for a client (M75b)
#   45   coop_enc.script (replaced), pf_dynamic_stashes.script: the marks of the stashes that are far from a client (hint of a stash, reward of a PDA game) by coordinates (M75c)
#   46   pf_guardian_compass_buffs.script (ixr_addons\zz_main): game_object has no __eq, compare by id (coop_same); before dev.138 the whole file came with the pack
#   47   surge_manager.script (the weather addon of Cord, ixr_addons\ixray-paradox-weather-unit*): get_nearest_cover returns nil while covers/ini are not set yet
#        (a restored surge task asks before bind_stalker calls initialize(); the host log had a Lua error ipairs(nil) when it started from a coop save)
#   48   Esc menu of the coop HOST: Save button (menu_main_mm_host in ui_mm_main*.xml, ui_main_menu.script; the window ui_coop_save.script and the DLL part UIMMShniaga.cpp come separately)
#   49   Esc menu: the Q key (instant quit, no question) is ignored inside a coop session (ui_main_menu.script; a script edit only, no DLL)
#   50   Esc menu of the coop HOST: Load button (menu_main_mm_host in ui_mm_main*.xml, 5th hover zone, ui_main_menu.script; the window is ui_coop_load.script, comes with the pack)
#   51   Esc menu of the coop HOST = the solo pause menu (Lua buttons, group gaps, Load before Save; Save/Load open the coop windows); the solo Save window does not list savedgames\coop (ui_main_menu.script, ui_save_dialog.script)
#   52   pf_dynamic_stashes.script: the metal detector (hand_radio) works for a CLIENT (the client asks the host, the host opens the nearest stash within 3 m for that player; coop_net.script detreq/detbox)
#   53   Yanov / bunker residents wake near ANY player (pf_yanov_station, pf_yanov_freedom_residents, pf_scientist_bunker), the hint and detector news goes to every player (pf_dynamic_stashes); the patcher also copies gamedata\spawns\all.spawn to gamedata\levels\pripyat_full\alife.spawn
#   54   lz_pda_hacking.script: guard alife() == nil on a coop client (client fallbacks in actor_owns_item / actual_item_section / scan_reflash_inventory, safe returns in server-only helpers) -- from PR #1 of pradigmaz
#   55   pf_winter_melt.script: guard alife() == nil on a coop client in initialize(), discover() and update() (skipped when the ~winter addon is not installed) -- from PR #1 of pradigmaz
#   56   pf_yanov_nimble_dialog.script: the car tip of Nimble for EVERY player (the mark goes to the clients over coop_net.script nimblemk; any living player within 5 m clears it)
#   57   lz_orders.script: the orders of the CLIENTS are saved with the world (one string in the pstor of the host actor, restored in initialize_state; host side only, no DLL)
#   58   ~pf-skad/*.script: guard alife() == nil on a coop client in 6 scripts (pf_skad_kit, pf_skad_patrol, pf_skad_romka, pf_skad_sweep, pf_skad_front, pf_skadovsk; skipped when ~pf-skad is not installed)
#   (13-15 patch one file in a chain; a file already at edit 14 or later is recognised, see Plan-LiteralChain)
#
# Usage (PowerShell):
#   powershell -ExecutionPolicy Bypass -File apply_coop_patch.ps1 -GameDir "C:\Games\Chronicles of Pripyat" -DryRun
#   powershell -ExecutionPolicy Bypass -File apply_coop_patch.ps1 -GameDir "C:\Games\Chronicles of Pripyat"
# -DryRun only reports what would change.
# Backups: <file>.bak_coop (created once, the first original is never overwritten).

param(
    [Parameter(Mandatory = $true)][string]$GameDir,
    [switch]$DryRun
)

$ErrorActionPreference = 'Stop'
$enc = [System.Text.Encoding]::GetEncoding(28591)   # Latin-1: byte-for-byte, files are not all UTF-8

if (-not (Test-Path -LiteralPath $GameDir)) {
    Write-Host "STOP: game folder not found: $GameDir"
    exit 1
}

$addon   = Join-Path $GameDir 'ixr_addons\zz_main' # COOP: dev.138 layout (was ixr_addons\zzzzzzzzzzzzzzzzzz_pf-field-archive-menu before dev.132)
$menuScr = Join-Path $addon 'scripts\ui_main_menu.script'
$xml1    = Join-Path $addon 'configs\ui\ui_mm_main.xml'
$xml2    = Join-Path $addon 'configs\ui\ui_mm_main_16.xml'
$saveScr = Join-Path $addon 'scripts\ui_save_dialog.script'

$pending  = @{}      # file path -> new text (already includes all planned edits for that file)
$problems = 0

function Get-CurrentText([string]$file) {
    if ($pending.ContainsKey($file)) { return $pending[$file] }
    return $enc.GetString([System.IO.File]::ReadAllBytes($file))
}

# Edit by regex: exactly $expected matches required (default 1).
# $marker = text that exists only after our edit (then the edit is reported as ALREADY).
function Plan-Regex([string]$file, [string]$label, [string]$marker, [string]$re, [string]$rep, [int]$expected = 1) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) {
        Write-Host "[ALREADY] $label"
        return
    }
    $n = [regex]::Matches($text, $re).Count
    if ($n -ne $expected) {
        Write-Host "[STOP]    $label : pattern matched $n times (expected $expected)"
        $script:problems++
        return
    }
    $pending[$file] = [regex]::Replace($text, $re, $rep)
    Write-Host "[WILL]    $label"
}

# Edit by exact text: exactly $expected occurrences required. $marker = text that exists only after the edit.
# Texts are given with LF; the file is edited as it is (the Lua files here use LF).
function Plan-Literal([string]$file, [string]$label, [string]$marker, [string]$old, [string]$new, [int]$expected = 1) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) {
        Write-Host "[ALREADY] $label"
        return
    }
    $n = 0
    $pos = 0
    while (($pos = $text.IndexOf($old, $pos, [System.StringComparison]::Ordinal)) -ge 0) { $n++; $pos += $old.Length }
    if ($n -ne $expected) {
        Write-Host "[STOP]    $label : text found $n times (expected $expected)"
        $script:problems++
        return
    }
    $pending[$file] = $text.Replace($old, $new)
    Write-Host "[WILL]    $label"
}

# Several candidate files (addon copies of the same Cord script). The FIRST one is the active copy and must match exactly;
# the others are patched only when they match (an older copy that differs is skipped, it is overridden by the active one anyway).
function Plan-LiteralOpt([string]$file, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if (-not (Test-Path -LiteralPath $file)) { return }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) { Write-Host "[ALREADY] $label (copy: $file)"; return }
    $n = 0
    $pos = 0
    while (($pos = $text.IndexOf($old, $pos, [System.StringComparison]::Ordinal)) -ge 0) { $n++; $pos += $old.Length }
    if ($n -eq 0) { Write-Host "[SKIP]    $label (copy differs, not patched: $file)"; return }
    if ($n -ne 1) { Write-Host "[STOP]    $label : text found $n times in $file"; $script:problems++; return }
    $pending[$file] = $text.Replace($old, $new)
    Write-Host "[WILL]    $label (copy: $file)"
}
function Plan-LiteralMulti([string[]]$files, [string]$label, [string]$marker, [string]$old, [string]$new) {
    Plan-Literal $files[0] $label $marker $old $new
    for ($i = 1; $i -lt $files.Count; $i++) { Plan-LiteralOpt $files[$i] $label $marker $old $new }
}
# Plan-LiteralMulti for an addon that a Kord build may not have (the ~winter addon is newer than some builds): no active file at all = nothing to patch, not a problem;
# a file that exists must match exactly, as in Plan-LiteralMulti.
function Plan-LiteralMultiIfInstalled([string[]]$files, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if (-not (Test-Path -LiteralPath $files[0])) { Write-Host "[SKIP]    $label (addon not installed: $($files[0]))"; return }
    Plan-LiteralMulti $files $label $marker $old $new
}
# An edit that adds one block at the end of a file (a later definition of a function replaces the earlier one).
function Plan-Append([string]$file, [string]$label, [string]$marker, [string]$block) {
    if (-not (Test-Path -LiteralPath $file)) { Write-Host "[MISSING] $label : $file"; $script:problems++; return }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) { Write-Host "[ALREADY] $label"; return }
    if (-not $text.EndsWith("`n")) { $text += "`n" }
    $pending[$file] = $text + $block
    Write-Host "[WILL]    $label"
}
# An edit whose own new text is changed by a LATER edit (edit 44 changes the text of hunks 10 and 16): it counts as done when ANY of the markers is in the file.
function Plan-LiteralMultiAny([string[]]$files, [string]$label, [string[]]$markers, [string]$old, [string]$new) {
    for ($i = 0; $i -lt $files.Count; $i++) {
        $f = $files[$i]
        if (-not (Test-Path -LiteralPath $f)) {
            if ($i -eq 0) { Plan-Literal $f $label $markers[0] $old $new }
            continue
        }
        $text = Get-CurrentText $f
        $done = $false
        foreach ($m in $markers) { if ($text.Contains($m)) { $done = $true } }
        if ($done) { Write-Host "[ALREADY] $label (copy: $f)"; continue }
        if ($i -eq 0) { Plan-Literal $f $label $markers[0] $old $new } else { Plan-LiteralOpt $f $label $markers[0] $old $new }
    }
}

# Edit 3: remove the btn_quit line inside the menu_main_mm block (and only there).
# No XML comment is added inside the block: the engine reads nodes by index.
function Plan-XmlQuit([string]$file, [string]$label) {
    if (-not (Test-Path -LiteralPath $file)) {
        Write-Host "[MISSING] $label : $file"
        $script:problems++
        return
    }
    $text    = Get-CurrentText $file
    $blockRe = [regex]::new('<menu_main_mm\b.*?</menu_main_mm>', 'Singleline')
    $lineRe  = [regex]::new('[ \t]*<btn name="btn_quit"[^>]*/>[ \t]*\r?\n')
    $blocks  = $blockRe.Matches($text)
    if ($blocks.Count -ne 1) {
        Write-Host "[STOP]    $label : menu_main_mm blocks = $($blocks.Count) (expected 1)"
        $script:problems++
        return
    }
    $lines = $lineRe.Matches($blocks[0].Value)
    if ($lines.Count -eq 0) {
        Write-Host "[ALREADY] $label"
        return
    }
    if ($lines.Count -ne 1) {
        Write-Host "[STOP]    $label : btn_quit lines in block = $($lines.Count) (expected 1)"
        $script:problems++
        return
    }
    $newBlock = $lineRe.Replace($blocks[0].Value, '')
    $pending[$file] = $text.Replace($blocks[0].Value, $newBlock)
    Write-Host "[WILL]    $label"
}

# ---- Edit 1: no startup artwork behind the Esc menu when a level is loaded ----
Plan-Regex $menuScr 'ui_main_menu.script: no startup artwork in a loaded session' `
    'COOP: no startup artwork' `
    '([ \t]*)(if alife\(\) == nil)( then\s*xml:InitStatic\("startup_background", self\))' `
    ('${1}-- COOP: no startup artwork when a level is loaded (coop session)' + "`r`n" + '${1}${2} and not (level.present and level.present())${3}')

# ---- Edit 2: one hover zone less in a loaded session (Esc menu has 3 buttons) ----
Plan-Regex $menuScr 'ui_main_menu.script: 3 hover zones in a loaded session' `
    'COOP: one hover zone less' `
    '([ \t]*)for index = 1, 4( do\s*\r?\n\s*local hit = xml:InitStatic\("main_hover_hit_")' `
    ('${1}-- COOP: one hover zone less when a level is loaded (coop Esc menu has 3 buttons)' + "`r`n" + '${1}for index = 1, ((level.present and level.present()) and 3 or 4)${2}')

# ---- Edit 3: remove the duplicate EXIT button from the in-game menu list ----
Plan-XmlQuit $xml1 'ui_mm_main.xml: no btn_quit in menu_main_mm'
Plan-XmlQuit $xml2 'ui_mm_main_16.xml: no btn_quit in menu_main_mm'

# ---- Edit 5: no main-menu music in the in-game Esc menu of a coop session ----
# pf_copyright_music treats "no alife()" as "main menu"; coop has a level but no alife.
$musicScr = Join-Path $GameDir 'ixr_addons\zz_radio_yanov\scripts\pf_copyright_music.script'
Plan-Regex $musicScr 'pf_copyright_music.script: no menu music when a level is loaded' `
    'COOP: no menu music in the in-game Esc menu' `
    'if state\.menu_active and alife\(\) == nil then start_menu_music\(\) end' `
    'if state.menu_active and alife() == nil and not level.present() then start_menu_music() end -- COOP: no menu music in the in-game Esc menu (coop has a level, but no alife)'
Plan-Regex $musicScr 'pf_copyright_music.script: in-game Esc menu in a loaded session' `
    'COOP: in-game Esc menu in coop' `
    'if alife\(\) ~= nil then' `
    'if alife() ~= nil or level.present() then -- COOP: in-game Esc menu in coop (no alife, level is loaded)'

# ---- Edit 4: F1 item spawner in a FreeMP session ----
$spw     = Join-Path $GameDir 'ixr_addons\zzzzzzzzzzzzzzz_pf-f1-item-spawner\scripts'
$catalog = Join-Path $spw 'pf_f1_item_catalog.script'
$actExpr = '(db.actor or level.get_view_entity())'

# 4a: F1 key and OnButton_load_spawn must not require db.actor (it is empty in coop)
Plan-Regex $menuScr 'ui_main_menu.script: F1 key without db.actor' `
    'DIK_F1 and (db.actor or level.get_view_entity())' `
    'DIK_F1 and db\.actor\b' `
    'DIK_F1 and (db.actor or level.get_view_entity())'
Plan-Regex $menuScr 'ui_main_menu.script: OnButton_load_spawn without db.actor' `
    'if not (db.actor or level.get_view_entity()) or not pf_stash_qa or' `
    'if not db\.actor or not pf_stash_qa or' `
    'if not (db.actor or level.get_view_entity()) or not pf_stash_qa or'

# 4b: the spawner scripts take the local actor from level.get_view_entity() when db.actor is empty
$spwCounts = [ordered]@{
    'pf_f1_item_catalog.script'   = 2
    'pf_f1_npc_catalog.script'    = 1
    'pf_f1_npc_spawner.script'    = 1
    'pf_f1_world_tools.script'    = 5
    'ui_pf_f1_item_spawner.script' = 4
}
foreach ($name in $spwCounts.Keys) {
    Plan-Regex (Join-Path $spw $name) "$name : db.actor -> local actor" `
        'db.actor or level.get_view_entity()' `
        'db\.actor\b' `
        $actExpr `
        $spwCounts[$name]
}

# 4c: item catalog: no A-Life in coop. Host spawns through the engine command, clients cannot.
$repInv = '-- COOP: in coop (even with A-Life) host spawns via console command, clients cannot' + "`r`n" +
    '                if not IsGameTypeSingle() or alife() == nil then' + "`r`n" +
    '                        if not OnServer() then return nil, "pf_f1_status_create_failed" end' + "`r`n" +
    '                        get_console():execute("coop_spawn_inv " .. section .. " 1")' + "`r`n" +
    '                        object = { id = 0 }' + "`r`n" +
    '                else' + "`r`n" +
    '                        object = alife():create(section, actor:position(), actor:level_vertex_id(), actor:game_vertex_id(), actor:id())' + "`r`n" +
    '                end'
Plan-Regex $catalog 'pf_f1_item_catalog.script: spawn into inventory through coop_spawn_inv' `
    'coop_spawn_inv' `
    'object = alife\(\):create\(\s*section, actor:position\(\), actor:level_vertex_id\(\),\s*actor:game_vertex_id\(\), actor:id\(\)\)' `
    $repInv
# 4d: files patched by an older version of this script: with A-Life the coop host must spawn through the command too
Plan-Regex $catalog 'pf_f1_item_catalog.script: coop host with A-Life spawns through coop_spawn_inv' `
    'in coop (even with A-Life) host spawns' `
    '-- COOP: FreeMP has no A-Life: host spawns via console command, clients cannot(\r?\n\s*)if alife\(\) == nil then' `
    '-- COOP: in coop (even with A-Life) host spawns via console command, clients cannot$1if not IsGameTypeSingle() or alife() == nil then'

$repWorld = 'if alife() == nil then return nil, "pf_f1_status_world_invalid" end -- COOP' + "`r`n" +
    '                object = alife():create(section, position, level_vertex_id, actor:game_vertex_id())'
Plan-Regex $catalog 'pf_f1_item_catalog.script: spawn into the world is refused in coop' `
    'object = alife():create(section, position, level_vertex_id, actor:game_vertex_id())' `
    'object = alife\(\):create\(\s*section, position, level_vertex_id, actor:game_vertex_id\(\)\)' `
    $repWorld

$repVeh = 'if alife() == nil then return nil, "pf_f1_status_world_invalid" end -- COOP' + "`r`n" +
    '        local object = alife():create(item.section, position, level_vertex_id, actor:game_vertex_id())'
Plan-Regex $catalog 'pf_f1_item_catalog.script: vehicle spawn is refused in coop' `
    'local object = alife():create(item.section, position, level_vertex_id, actor:game_vertex_id())' `
    'local object = alife\(\):create\(\s*item\.section, position, level_vertex_id, actor:game_vertex_id\(\)\)' `
    $repVeh

Plan-Regex $catalog 'pf_f1_item_catalog.script: no pstor_store without A-Life' `
    'if alife() ~= nil then xr_logic.pstor_store' `
    'xr_logic\.pstor_store\(actor, "pf_spawner_used", true\)' `
    'if alife() ~= nil then xr_logic.pstor_store(actor, "pf_spawner_used", true) end -- COOP' `
    2

# ---- Edit 6: dynamic_callbacks.lua: one failing callback must not cancel the rest on a client ----
# On a clean client (no alife()) solo scripts fail inside the callback loop; the loop had no pcall,
# so later callbacks (e.g. the wristwatch update) never ran. On the host nothing changes.
$cbFile = Join-Path $GameDir 'gamedata\scripts\ixray_system\dynamic_callbacks.lua'
$cbOldA = @'
function SendScriptCallback(name,...)
	if (intercepts[name]) then
		for func_or_userdata,v in pairs(intercepts[name]) do
			if (type(func_or_userdata) == "function") then
'@
$cbOldA = $cbOldA.Replace("`r`n", "`n")
$cbNewA = @'
-- COOP: on a clean client (no A-Life) many solo scripts fail. The callbacks live in a hash table (pairs() order is arbitrary),
-- so ONE failing callback used to cancel every callback after it (e.g. the wristwatch never updated on the client).
-- Here each callback runs under pcall on a client, the first error of each callback goes to coop_lua.log. The host is unchanged.
local coop_cb_logged = {}
local function coop_cb_error(name, key, err)
	if coop_cb_logged[key] then return end
	coop_cb_logged[key] = true
	pcall(function()
		local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
		if f then f:write("[coop-cb] callback '" .. tostring(name) .. "' error (further identical errors are not logged): " .. tostring(err) .. "\n") f:close() end
	end)
end
local function coop_cb_call(name, key, ...)
	local ok, err
	if (type(key) == "function") then
		ok, err = pcall(key, ...)
	elseif (key[name]) then
		ok, err = pcall(key[name], key, ...)
	else
		return
	end
	if not ok then coop_cb_error(name, key, err) end
end

function SendScriptCallback(name,...)
	local coop_ok, coop_srv = pcall(OnServer) -- COOP: no level yet = not a client
	local coop_safe = coop_ok and coop_srv == false -- COOP: remote client
	if (intercepts[name]) then
		for func_or_userdata,v in pairs(intercepts[name]) do
			if coop_safe then
				coop_cb_call(name, func_or_userdata, ...)
			elseif (type(func_or_userdata) == "function") then
'@
$cbNewA = $cbNewA.Replace("`r`n", "`n")
$cbOldB = @'
				func(...)
'@
$cbOldB = $cbOldB.Replace("`r`n", "`n")
$cbNewB = @'
				if coop_safe then coop_cb_call(name, func, ...) else func(...) end -- COOP
'@
$cbNewB = $cbNewB.Replace("`r`n", "`n")
Plan-Literal $cbFile 'dynamic_callbacks.lua: callbacks under pcall on a client' `
    'local coop_cb_logged = {}' $cbOldA $cbNewA
Plan-Literal $cbFile 'dynamic_callbacks.lua: timed updates under pcall on a client' `
    'coop_cb_call(name, func, ...)' $cbOldB $cbNewB

# ---- Edit 7: ui_main_menu.script: coop host has alife() too, the menu must treat it as non-solo ----
# Without it the host with A-Life loses the "Exit" button (the menu thinks it is a solo game).
Plan-Literal $menuScr 'ui_main_menu.script: coop_solo_alife() helper' `
    'local function coop_solo_alife()' `
    "class `"main_menu`" (CUIScriptWnd)`n" `
    ("-- COOP: true only in a real solo A-Life game. The coop host has alife() too, but the menu must behave as in the non-solo case.`nlocal function coop_solo_alife()`n`treturn alife() ~= nil and IsGameTypeSingle()`nend`n`nclass `"main_menu`" (CUIScriptWnd)`n")
Plan-LiteralMultiAny @($menuScr) 'ui_main_menu.script: use_instant_main_hover' `
    @('use_instant_main_hover = not coop_solo_alife()', 'use_instant_main_hover = not coop_pause_menu()') `
    'use_instant_main_hover = alife() == nil' `
    'use_instant_main_hover = not coop_solo_alife()'
Plan-LiteralMultiAny @($menuScr) 'ui_main_menu.script: shniaga_node' `
    @('shniaga_node			= not coop_solo_alife() and', 'shniaga_node			= not coop_pause_menu() and') `
    'shniaga_node			= alife() == nil and' `
    'shniaga_node			= not coop_solo_alife() and'
Plan-LiteralMultiAny @($menuScr) 'ui_main_menu.script: main_quit' `
    @('if not coop_solo_alife() and xml:NodeExist("main_quit", 0) then', 'if not coop_pause_menu() and xml:NodeExist("main_quit", 0) then') `
    'if alife() == nil and xml:NodeExist("main_quit", 0) then' `
    'if not coop_solo_alife() and xml:NodeExist("main_quit", 0) then'
Plan-Literal $menuScr 'ui_main_menu.script: condition at line ~297' `
    'if ( not coop_solo_alife()) then' `
    'if ( alife() == nil) then' `
    'if ( not coop_solo_alife()) then'
Plan-Literal $menuScr 'ui_main_menu.script: condition at line ~399' `
    'if (coop_solo_alife()) then' `
    'if (alife() ~= nil) then' `
    'if (coop_solo_alife()) then'

# ---- Edit 8: main menu button COOP above EXIT (the connection window ui_coop_menu.script, ui_mm_coop*.xml and the strings come with the pack) ----
$coopXmlOld = '    <main_quit x="0" y="530" width="360" height="54" stretch="1">'
$coopXmlNew = @'
    <!-- COOP: coop menu button above EXIT -->
    <main_coop x="0" y="470" width="360" height="54" stretch="1">
        <texture>pf_fa_transparent</texture>
        <text x="76" y="0" width="260" height="54" font="ui_font_pf_fa_menu" align="l" vert_align="c">pf_fa_coop</text>
        <text_color>
            <e r="214" g="210" b="199"/>
            <h r="214" g="210" b="199"/>
            <t r="197" g="138" b="50"/>
            <d r="110" g="108" b="101"/>
        </text_color>
    </main_coop>

    <main_quit x="0" y="530" width="360" height="54" stretch="1">
'@
$coopXmlNew = $coopXmlNew.Replace("`r`n", "`n").TrimEnd("`n")
Plan-Literal $xml1 'ui_mm_main.xml: COOP button' '<main_coop ' $coopXmlOld $coopXmlNew
Plan-Literal $xml2 'ui_mm_main_16.xml: COOP button' '<main_coop ' $coopXmlOld $coopXmlNew

Plan-Literal $menuScr 'ui_main_menu.script: COOP button control' `
    'self.main_coop = xml:Init3tButton' `
    "`t`tself:Register(self.main_quit, `"btn_quit`")`n`tend`n" `
    ("`t`tself:Register(self.main_quit, `"btn_quit`")`n`tend`n`n`t-- COOP: coop menu button above EXIT, only in the startup main menu (no level loaded)`n`tif not coop_solo_alife() and not (level.present and level.present()) and xml:NodeExist(`"main_coop`", 0) then`n`t`tself.main_coop = xml:Init3tButton(`"main_coop`", self)`n`t`tself:Register(self.main_coop, `"btn_coop`")`n`tend`n")
Plan-Literal $menuScr 'ui_main_menu.script: COOP button hover' `
    'self.main_coop:IsCursorOverWindow()' `
    "`tfor index, hit in ipairs(self.main_hover_hits) do`n`t`tif hit:IsCursorOverWindow() then`n" `
    ("`t-- COOP: hover for the coop button (same selector as EXIT)`n`tif self.main_coop ~= nil and self.main_coop:IsCursorOverWindow() then`n`t`tlocal position = self.main_hover_selector:GetWndPos()`n`t`tposition.y = 470`n`t`tself.main_hover_selector:SetWndPos(position)`n`t`tself.main_hover_selector:Show(true)`n`t`treturn`n`tend`n`n`tfor index, hit in ipairs(self.main_hover_hits) do`n`t`tif hit:IsCursorOverWindow() then`n")
Plan-Literal $menuScr 'ui_main_menu.script: COOP button callback' `
    'self.OnButton_coop_clicked,' `
    "`tself:AddCallback(`"btn_quit_to_mm`"," `
    ("`tself:AddCallback(`"btn_coop`",`t`tui_events.BUTTON_CLICKED,`t`t`t`tself.OnButton_coop_clicked,`t`t`tself) -- COOP`n`tself:AddCallback(`"btn_quit_to_mm`",")
Plan-Literal $menuScr 'ui_main_menu.script: COOP window handler' `
    'function main_menu:OnButton_coop_clicked()' `
    "function main_menu:OnButton_load_clicked()`n" `
    ("-- COOP: coop connection window (ui_coop_menu.script)`nfunction main_menu:OnButton_coop_clicked()`n`tif self.coop_dlg == nil then`n`t`tself.coop_dlg = ui_coop_menu.coop_dialog()`n`t`tself.coop_dlg.owner = self`n`tend`n`tself.coop_dlg:Refresh()`n`tself.coop_dlg:ShowDialog(true)`n`tself:HideDialog()`n`tself:Show(false)`nend`n`nfunction main_menu:OnButton_load_clicked()`n")

# ---- Edits 9-11: Cord scripts that carry coop changes (stashes for every player, helmet quiet window, client update chain) ----
# The first path of each list is the ACTIVE copy (the addon that sorts last): it must match exactly. Other copies are patched when they match, else skipped.

$files9 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$o = @'
			impl.position_distance_sqr(actor_position, slot.point) > DEMATERIALIZE_DISTANCE_SQR) then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			impl.coop_min_distance_sqr(actor_position, slot.point) > DEMATERIALIZE_DISTANCE_SQR) then -- COOP: nearest player
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 1/16 (orig. line 1968)' $n $o $n
$o = @'
function remember_actor_item(item)
	local server_item = item and alife():object(item:id(), true) or nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function remember_actor_item(item)
	if alife() == nil then return end -- COOP: client has no A-Life (the solo hero's item callback fires there on disconnect)
	local server_item = item and alife():object(item:id(), true) or nil
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 2/16 (orig. line 3146)' $n $o $n
$o = @'
	if actor_position and impl.position_distance_sqr(actor_position, point) <= MATERIALIZE_DISTANCE_SQR then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if actor_position and impl.coop_min_distance_sqr(actor_position, point) <= MATERIALIZE_DISTANCE_SQR then -- COOP: nearest player
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 3/16 (orig. line 3932)' $n $o $n
$o = @'
		impl.position_distance_sqr(actor_position, slot.point) >=
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		impl.coop_min_distance_sqr(actor_position, slot.point) >=
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 4/16 (orig. line 4351)' $n $o $n
$o = @'
	local count = 0
	if check_discovery then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local count = 0
	local coop_seen = {}
	if check_discovery then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 5/16 (orig. line 4361)' $n $o $n
$o = @'
	if check_discovery then
		-- Reuse the manager's existing spatial index. At the current maximum
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if check_discovery then
		for _, actor_position in ipairs(impl.coop_positions or { actor_position }) do -- COOP: every player
		-- Reuse the manager's existing spatial index. At the current maximum
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 6/16 (orig. line 4362)' $n $o $n
$o = @'
								count = count + 1
								work[count] = index
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
								if not coop_seen[index] then
									coop_seen[index] = true
									count = count + 1
									work[count] = index
								end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 7/16 (orig. line 4380)' $n $o $n
$o = @'
			end
		end
	end
	if check_markers then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			end
		end
		end -- COOP: players
	end
	if check_markers then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 8/16 (orig. line 4388)' $n $o $n
$o = @'
	if not check_markers and actor_position.x == state.discovery_x and
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if not check_markers and not impl.coop_multi and actor_position.x == state.discovery_x and
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 9/16 (orig. line 4415)' $n $o $n
$o = @'
	end
	if discovered_any then news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil) end
	return actor_position
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	end
	if discovered_any then
		news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", DISCOVERY_MESSAGE) -- COOP: clients too
	end
	return actor_position
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiAny $files9 'pf_dynamic_stashes.script: hunk 10/16 (orig. line 4435)' @($n, 'impl.coop_discovery_message() -- COOP: edit 44, the finders and the players near them (was: everybody)') $o $n
$o = @'
function on_inventory_box_open(box)
	if not SYSTEM_ENABLED then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function on_inventory_box_open(box)
	-- COOP: a client has no A-Life; the host runs the search for it (coop_net.script, "boxopen")
	if alife() == nil then
		if box and coop_net and coop_net.send_host then coop_net.send_host("boxopen", tostring(box:id())) end
		return false
	end
	if not SYSTEM_ENABLED then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 11/16 (orig. line 5687)' $n $o $n
$o = @'
	local point_distance_sqr = impl.position_distance_sqr(actor_position, slot.point)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local point_distance_sqr = impl.coop_min_distance_sqr(actor_position, slot.point) -- COOP: nearest player
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 12/16 (orig. line 5856)' $n $o $n
$o = @'
end

function update()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
end

-- COOP: positions of all coop players (the host's own actor included). Stashes are materialised, discovered and retired around EVERY player,
-- not only around the host. impl.coop_positions is refreshed at the start of every update().
function impl.coop_refresh_positions()
	local list = {}
	pcall(function()
		local reg = coop_actor and coop_actor.players and coop_actor.players() or nil
		if reg then
			for _, o in pairs(reg) do
				local alive = true
				pcall(function() alive = o:alive() end)
				if alive then list[#list + 1] = o:position() end
			end
		end
	end)
	if #list == 0 and db.actor then list[1] = db.actor:position() end
	impl.coop_positions = list
	impl.coop_multi = #list > 1
end

-- COOP: squared distance from a point to the nearest coop player (falls back to the given actor position)
function impl.coop_min_distance_sqr(actor_position, point)
	local best = impl.position_distance_sqr(actor_position, point)
	local list = impl.coop_positions
	if list then
		for i = 1, #list do
			local d = impl.position_distance_sqr(list[i], point)
			if d < best then best = d end
		end
	end
	return best
end

-- COOP: replicate the discovered-stash map marks to the clients (host only; channel: coop_net.script).
-- The full list is sent when it changes and every 20 s (late join). Format: "<box id>,<tier letter>,<eye 0/1>;" per stash.
function impl.coop_sync_markers(now)
	if now < (impl.coop_next_sync or 0) then return end
	impl.coop_next_sync = now + 300 -- COOP: was 2000, faster marks for clients
	local parts, count = {}, 0
	for _, slot in ipairs(slots) do
		if count < 450 and slot.id and slot.state and slot.state.discovered and
			not slot.state.depleted and tier_data[slot.tier] and impl.marker_box(slot) then
			count = count + 1
			parts[count] = slot.id .. "," .. string.sub(slot.tier, 1, 1) .. "," ..
				(slot.state.item_taken == true and "1" or "0") .. ";"
		end
	end
	local payload = table.concat(parts)
	if payload ~= impl.coop_last_payload or now >= (impl.coop_next_full or 0) then
		impl.coop_last_payload = payload
		impl.coop_next_full = now + 20000
		coop_net.send("stash", payload)
	end
end

function update()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 13/16 (orig. line 5900)' 'impl.coop_next_sync = now + 300 -- COOP: was 2000, faster marks for clients' $o $n
$o = @'
	local now = time_global()
	local actor_position = nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local now = time_global()
	impl.coop_refresh_positions() -- COOP: all players
	local actor_position = nil
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 14/16 (orig. line 5903)' $n $o $n
$o = @'
	impl.update_stash_markers(now, actor_position)
	local current_physical = impl.retire_far_undiscovered(actor_position)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	impl.update_stash_markers(now, actor_position)
	pcall(impl.coop_sync_markers, now) -- COOP: marks for the coop clients
	local current_physical = impl.retire_far_undiscovered(actor_position)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files9 'pf_dynamic_stashes.script: hunk 15/16 (orig. line 5929)' $n $o $n
$o = @'
	end
	if discovered_any then news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil) end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	end
	if discovered_any then
		news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", DISCOVERY_MESSAGE) -- COOP: clients too
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiAny $files9 'pf_dynamic_stashes.script: hunk 16/16 (orig. line 5946)' @($n, 'impl.coop_discovery_message() -- COOP: edit 44, the finders and the players near them (was: everybody)') $o $n

$files10 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\lz_nm_equipment.script'))
$o = @'
	local current_section = helmet and helmet:section() or nil
	if not state.helmet_slot_initialized then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local current_section = helmet and helmet:section() or nil
	-- COOP: helmfix. In coop the start kit arrives in a batch after the actor spawns, so the helmet slot flaps for a moment and the
	-- unequip/equip pair played in a random order. For every new actor object (a respawn is a new object) follow the slot silently
	-- for a few seconds and play animations only for real changes after that. Solo is untouched.
	if _G.IsGameTypeSingle ~= nil and IsGameTypeSingle() == false then
		local coop_now = time_global()
		local coop_aid = db.actor:id()
		if state.coop_helm_actor_id ~= coop_aid then
			state.coop_helm_actor_id = coop_aid
			state.coop_helm_quiet_until = coop_now + 10000
			state.pending_helmet_animation = nil
			state.pending_helmet_animation_next = nil
		end
		if coop_now < (state.coop_helm_quiet_until or 0) then
			state.helmet_slot_initialized = true
			state.helmet_slot_id = current_id
			state.helmet_slot_section = current_section
			return
		end
	end
	if not state.helmet_slot_initialized then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files10 'lz_nm_equipment.script (helmet): hunk 1/1 (orig. line 1530)' $n $o $n

$o = @'
		if db.actor:is_talking() then return end
		local menu = ActorMenu and ActorMenu.get_actor_menu and ActorMenu.get_actor_menu() or nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if db.actor:is_talking() then return end
		-- COOP: swap2. The gear exchange window of the coop (a Lua window) is a modal dialog too: the animator would hide it from outside.
		local coop_swap_ok, coop_swap_busy = pcall(function() return coop_swap.is_ui_open() end)
		if coop_swap_ok and coop_swap_busy then return end
		local menu = ActorMenu and ActorMenu.get_actor_menu and ActorMenu.get_actor_menu() or nil
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files10 'lz_nm_equipment.script (helmet): hunk 2/2 (swap2, near orig. line 1560)' 'COOP: swap2' $o $n

$files11 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\lz_new_mechanics.script'))
$o = @'
	lz_nm_world.update_sleep()
	if lz_orders and lz_orders.update then lz_orders.update() end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	lz_nm_world.update_sleep()
	-- COOP: helmfix. A coop client has no alife(): lz_orders.update and update_cleanup walk the server objects and threw on every
	-- tick, which aborted the whole chain (the helmet animation never ran). On the client run only the local helmet step.
	if alife() == nil then
		lz_nm_equipment.update_headgear_slot()
		return
	end
	if lz_orders and lz_orders.update then lz_orders.update() end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files11 'lz_new_mechanics.script (client chain): hunk 1/1 (orig. line 343)' $n $o $n

$files12 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\se_zones.script'))
$o = @'
local function pf_actor_distance_sqr(zone)
	local simulator = alife()
	local actor = simulator and simulator:actor()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: in coop alife():actor() is the unmoving solo hero (a ghost at the spawn point), so only the zones around the spawn ever came online.
-- The engine function alife():coop_player_distance_sqr(pos) returns the squared distance to the NEAREST LIVING PLAYER (to the hero in single player
-- or when coop_alife_switch is 0). pf_coop_dist_state: nil = not probed yet, true/false = the engine has / has not that function.
local pf_coop_dist_state = nil
local function pf_actor_distance_sqr(zone)
	local simulator = alife()
	if simulator and pf_coop_dist_state ~= false then -- COOP
		local ok, d = pcall(function() return simulator:coop_player_distance_sqr(zone.position) end)
		if ok and type(d) == "number" then
			pf_coop_dist_state = true
			return d
		end
		if pf_coop_dist_state == nil then pf_coop_dist_state = false end
	end
	local actor = simulator and simulator:actor()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files12 'se_zones.script (zones by the distance to the nearest player): hunk 1/1 (orig. line 100)' $n $o $n

# COOP: edits 13 and 14 are CHAINED: edit 14 inserts lines inside the text that edit 13 added (registry, find_next_state_check, equipped_ids,
# collect_eligible_items, end block), so on a file that is already at edit 14 or later the markers of edit 13 no longer match and the edit would be
# planned a second time (STOP / a doubled block). The file state is checked once below: when the end block of edit 14 is there, edits 13 and 14 are skipped.
# Edit 15 only adds text, its markers stay valid, so it needs no such check.
function Plan-LiteralChain([string[]]$files, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if ($script:ordersAt14) { return }
    Plan-LiteralMulti $files $label $marker $old $new
}

# COOP: edit 17 REPLACES the block that edit 16 added, so on a file that already has edit 17 the hunk of edit 16 must be skipped (its marker is gone and it would insert the block again).
function Plan-LiteralChain17([string[]]$files, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if ($script:ordersAt17) { return }
    Plan-LiteralMulti $files $label $marker $old $new
}

# Edit 13: personal orders (lz_orders). Only the ACTIVE copy of the script is patched (the later addon name wins; the client error lz_orders:1350 lands in it).
$files13 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\lz_orders.script'))
$script:ordersAt14 = $false
$ordersFile = $files13[0]
if (Test-Path -LiteralPath $ordersFile) {
    if ((Get-CurrentText $ordersFile).Contains('function coop_on_deliver(actor_id, payload)')) {
        $script:ordersAt14 = $true
        Write-Host '[ALREADY] lz_orders.script (personal orders + delivery + payment of a client): edits 13 and 14 are in place'
    }
}
$script:ordersAt17 = $false
if (Test-Path -LiteralPath $ordersFile) {
    if ((Get-CurrentText $ordersFile).Contains('-- COOP: personal orders, step 5b. CLIENT: the map mark of an order is bound to its task')) { $script:ordersAt17 = $true }
}
$o = @'
	points_spawned_for_session = false
}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	points_spawned_for_session = false
}

-- COOP: personal orders. The board (slots, schedule, next_refresh, order_counter) is ONE for the whole world: the host generates and refreshes it.
-- The accepted orders (active) and the delivered orders waiting for the payment (pending) belong to a player. The file-local lists active/pending
-- stay the lists of the "current player", so the solo logic below is unchanged; coop_players keeps the lists of every player by the player key.
-- The host acts for a client with impl.coop_run_as(key, actor, fn) (the end of this file): the lists are switched and coop_remote_key is set, so the
-- effects that belong to a machine (messages, tasks, map marks) go to that player instead of the host.
local coop_players = {}
local coop_host_key = nil
local coop_remote_key = nil   -- the player the host is acting for, nil = the host itself
local coop_remote_actor = nil -- that player actor object (host side)

-- COOP: the player key is the name of the player actor object (the engine names the actor object after the player nick).
function impl.coop_key_of(obj)
	if not obj then return nil end
	local ok, name = pcall(function() return obj:name() end)
	if ok and name and name ~= "" then return name end
	return nil
end

-- COOP: called when the host lists are loaded (the end of initialize_state): they become the lists of the host player.
function impl.coop_register_host()
	coop_host_key = impl.coop_key_of(db.actor) or "host"
	coop_players = {}
	coop_players[coop_host_key] = { active = active, pending = pending }
	printf("[coop-orders] host player key = %s", tostring(coop_host_key))
end

-- COOP: calls fn(order) for the orders of EVERY player (world level checks: busy clients, used templates, the next deadline).
function impl.coop_for_each(kind, fn)
	local seen = false
	for _, lists in pairs(coop_players) do
		seen = true
		for _, order in ipairs(lists[kind]) do fn(order) end
	end
	if not seen then
		-- the registry is empty while the state is being loaded: the current lists are the only ones
		local current = (kind == "active") and active or pending
		for _, order in ipairs(current) do fn(order) end
	end
end

-- COOP: the lists of the host player (the save file holds these, whoever is the current player)
function impl.coop_host_lists()
	local lists = coop_host_key and coop_players[coop_host_key] or nil
	if lists then return lists.active, lists.pending end
	return active, pending
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 1/24 (registry block (after the impl table))' $n $o $n
$o = @'
	schedule, next_refresh, slots, active, pending = {}, {}, {}, {}, {}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	schedule, next_refresh, slots, active, pending = {}, {}, {}, {}, {}
	coop_players, coop_host_key = {}, nil -- COOP: the registry is rebuilt at the end of initialize_state
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 2/24 (initialize_state: reset the registry)' $n $o $n
$o = @'
	state_loaded = true
	save_state()
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	state_loaded = true
	impl.coop_register_host() -- COOP: personal orders, the loaded lists are the host lists
	save_state()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 3/24 (initialize_state: register the host lists)' $n $o $n
$o = @'
	local active_parts = {}
	for _, order in ipairs(active) do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local host_active, host_pending = impl.coop_host_lists() -- COOP: the save file holds the host lists, whoever is the current player
	local active_parts = {}
	for _, order in ipairs(host_active) do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 4/24 (save_state: host active list)' $n $o $n
$o = @'
	local pending_parts = {}
	for _, order in ipairs(pending) do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local pending_parts = {}
	for _, order in ipairs(host_pending) do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 5/24 (save_state: host pending list)' $n $o $n
$o = @'
	for index = 1, SLOT_COUNT do mark(slots[index]) end
	for _, order in ipairs(active) do mark(order.template_id) end
	return used
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	for index = 1, SLOT_COUNT do mark(slots[index]) end
	impl.coop_for_each("active", function(order) mark(order.template_id) end) -- COOP: the orders of every player
	return used
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 6/24 (used_templates: orders of every player)' $n $o $n
$o = @'
	for _, order in ipairs(active) do mark(order.template_id) end
	for _, order in ipairs(pending) do mark(order.template_id) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	-- COOP: the orders of every player
	impl.coop_for_each("active", function(order) mark(order.template_id) end)
	impl.coop_for_each("pending", function(order) mark(order.template_id) end)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 7/24 (used_clients: orders of every player)' $n $o $n
$o = @'
	for _, order in ipairs(active) do
		if order.deadline_at and (not result or order.deadline_at < result) then result = order.deadline_at end
	end
	for _, order in ipairs(pending) do
		if order.payment_at and (not result or order.payment_at < result) then result = order.payment_at end
		local available_at = order.delivered_at + DROP_POINT_COOLDOWN
		if available_at > now and (not result or available_at < result) then result = available_at end
	end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	-- COOP: the deadlines and the payment times of every player
	impl.coop_for_each("active", function(order)
		if order.deadline_at and (not result or order.deadline_at < result) then result = order.deadline_at end
	end)
	impl.coop_for_each("pending", function(order)
		if order.payment_at and (not result or order.payment_at < result) then result = order.payment_at end
		local available_at = order.delivered_at + DROP_POINT_COOLDOWN
		if available_at > now and (not result or available_at < result) then result = available_at end
	end)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 8/24 (find_next_state_check: every player)' $n $o $n
$o = @'
local function message(id_or_text)
	if db.actor and news_manager and news_manager.send_tip then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function message(id_or_text)
	if coop_remote_key then -- COOP: the text goes to the player the host is acting for
		impl.coop_tell(coop_remote_key, id_or_text)
		return
	end
	if db.actor and news_manager and news_manager.send_tip then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 9/24 (message: to the player the host acts for)' $n $o $n
$o = @'
function impl.give_native_task(order)
	if not db.actor then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function impl.give_native_task(order)
	if not db.actor then return end
	if coop_remote_key then return end -- COOP: the task of a client is made on the client machine
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 10/24 (give_native_task: not for a client)' $n $o $n
$o = @'
function impl.finish_native_task(order, state)
	if not db.actor then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function impl.finish_native_task(order, state)
	if not db.actor then return end
	if coop_remote_key then return end -- COOP: the task of a client is made on the client machine
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 11/24 (finish_native_task: not for a client)' $n $o $n
# COOP: eng324/dev.148: Kord added lines (the minios shop points) between the function header and the loop, so the anchor is the header line only.
$o = @'
local function refresh_point_markers()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function refresh_point_markers()
	if coop_remote_key then return end -- COOP: the map marks of a client are made on the client machine
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 12/24 (refresh_point_markers: not for a client)' $n $o $n
$o = @'
	if #points == 0 or not db.actor then return nil end
	local actor_position = db.actor:position()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if #points == 0 or not db.actor then return nil end
	local actor_position = (coop_remote_actor or db.actor):position() -- COOP: the nearest dropbox to the player who accepts
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 13/24 (choose_drop_point: nearest to the player who accepts)' $n $o $n
$o = @'
	local result = {}
	if not db.actor then return result end
	for slot = 1, 16 do
		local item = db.actor:item_in_slot(slot)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
	if not owner then return result end
	for slot = 1, 16 do
		local item = owner:item_in_slot(slot)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 14/24 (equipped_ids: inventory of the player)' $n $o $n
$o = @'
	local result = {}
	if not db.actor then return result end
	local equipped = equipped_ids()
	local function collect(_, item)
		if not item or equipped[item:id()] or db.actor:is_on_belt(item) then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
	if not owner then return result end
	local equipped = equipped_ids()
	local function collect(_, item)
		if not item or equipped[item:id()] or owner:is_on_belt(item) then return end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 15/24 (collect_eligible_items: inventory of the player (1/2))' $n $o $n
$o = @'
	db.actor:iterate_inventory(collect, db.actor)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	owner:iterate_inventory(collect, owner)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 16/24 (collect_eligible_items: inventory of the player (2/2))' $n $o $n
$o = @'
function accept_order(slot_index)
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function accept_order(slot_index)
	if alife() == nil then return impl.coop_client_accept(slot_index) end -- COOP: a coop client asks the host
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 17/24 (accept_order: a client asks the host)' $n $o $n
$o = @'
		utf8_text(order_title(entry)), utf8_text(point_name(order.point_id))
	))
	refresh_ui()
	return true
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		utf8_text(order_title(entry)), utf8_text(point_name(order.point_id))
	))
	refresh_ui()
	impl.coop_push_all() -- COOP: the taken slot disappears on every client board
	return true
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 18/24 (accept_order: the board changed for every player)' $n $o $n
$o = @'
		if impl.fail_expired(now) then changed = true end
		if impl.pay_due_orders(now) then changed = true end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if impl.fail_expired(now) then changed = true end
		if impl.coop_maintain_remote(now) then changed = true end -- COOP: the same for the clients
		if impl.pay_due_orders(now) then changed = true end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 19/24 (update: orders of the clients expire)' $n $o $n
$o = @'
	if changed or refresh_due then refresh_ui() end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if changed or refresh_due then refresh_ui() end
	if changed then impl.coop_push_all() end -- COOP: every client sees the new board
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 20/24 (update: push the new board to the clients)' $n $o $n
$o = @'
function get_board_state()
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function get_board_state()
	if alife() == nil then return impl.coop_client_state() end -- COOP: a coop client shows what the host sent
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 21/24 (get_board_state: client)' $n $o $n
$o = @'
function get_available_orders()
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function get_available_orders()
	if alife() == nil then return impl.coop_client_avail() end -- COOP: a coop client shows what the host sent
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 22/24 (get_available_orders: client)' $n $o $n
$o = @'
function get_accepted_orders()
	initialize_state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function get_accepted_orders()
	if alife() == nil then return impl.coop_client_accepted() end -- COOP: a coop client shows what the host sent
	initialize_state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 23/24 (get_accepted_orders: client)' $n $o $n
$o = @'
class "lz_nm_order_dropbox_binder" (object_binder)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: personal orders, step 2. HOST: a client asks for its board (coop_on_request) or takes a slot (coop_on_accept); the host does it with the
-- lists of that player and sends the result back through coop_net (the handlers are registered in coop_net.script). CLIENT: the getters above return
-- the last snapshot of the host; "accept" is a request to the host. A snapshot is two messages (ordsnapa: the board, ordsnapb: the accepted orders)
-- addressed by the player key; every client reads only its own. The texts are made on the host (the host language).
local COOP_GS, COOP_RS, COOP_US = "\29", "\30", "\31"
local COOP_AVAIL_FIELDS = { "slot", "title", "descr", "items", "deadline", "reward", "can_accept" }
local COOP_ACCEPTED_FIELDS = { "id", "title", "descr", "items", "deadline", "reward", "status", "sort_time", "pending" }
local COOP_NUMBER_FIELDS = { slot = true, sort_time = true }
local COOP_BOOL_FIELDS = { can_accept = true, pending = true }
local COOP_ASK_AGAIN_MS = 30000

local function coop_enc_records(list, fields)
	local records = {}
	for _, row in ipairs(list or {}) do
		local cells = {}
		for i, name in ipairs(fields) do
			local value = row[name]
			if value == nil then value = "" end
			cells[i] = (string.gsub(tostring(value), "[\29\30\31]", " "))
		end
		table.insert(records, table.concat(cells, COOP_US))
	end
	return table.concat(records, COOP_RS)
end

local function coop_dec_records(text, fields)
	local list = {}
	if not text or text == "" then return list end
	for _, record in ipairs(split(text, COOP_RS)) do
		local cells = split(record, COOP_US)
		local row = {}
		for i, name in ipairs(fields) do
			local value = cells[i] or ""
			if COOP_NUMBER_FIELDS[name] then
				value = tonumber(value) or 0
			elseif COOP_BOOL_FIELDS[name] then
				value = (value == "true")
			end
			row[name] = value
		end
		table.insert(list, row)
	end
	return list
end

-- HOST: runs fn as the player `key` (its lists, its inventory, effects to it). The host lists and the shared board are not touched.
function impl.coop_run_as(key, actor_obj, fn)
	initialize_state()
	if not state_loaded or not key or key == coop_host_key then return false end
	local lists = coop_players[key]
	if not lists then
		lists = { active = {}, pending = {} }
		coop_players[key] = lists
	end
	local saved_active, saved_pending = active, pending
	local saved_key, saved_actor = coop_remote_key, coop_remote_actor
	active, pending = lists.active, lists.pending
	coop_remote_key, coop_remote_actor = key, actor_obj
	local ok, err = pcall(fn)
	active, pending = saved_active, saved_pending
	coop_remote_key, coop_remote_actor = saved_key, saved_actor
	if not ok then
		printf("! [coop-orders] action for [%s] failed: %s", tostring(key), tostring(err))
		return false
	end
	return true
end

-- HOST: remember the actor object id of the player (it changes at every respawn; the key does not)
function impl.coop_track(key, actor_obj)
	local lists = coop_players[key]
	if not lists then
		lists = { active = {}, pending = {} }
		coop_players[key] = lists
	end
	if actor_obj then lists.actor_id = actor_obj:id() end
end

-- HOST: a text for the player (shown by its machine)
function impl.coop_tell(key, text)
	pcall(function() coop_net.send("ordmsg", tostring(key) .. COOP_GS .. tostring(text)) end)
end

-- HOST: the board and the accepted orders of the player, as the PDA of that player would read them
function impl.coop_send_snapshot(key, actor_obj)
	local out = {}
	local done = impl.coop_run_as(key, actor_obj, function()
		out.state = get_board_state()
		out.avail = get_available_orders()
		out.accepted = get_accepted_orders()
	end)
	if not done or not out.state then return end
	local head = tostring(key) .. COOP_GS
	local part_a = head .. tostring(out.state.active) .. "," .. tostring(out.state.limit) .. "," .. (out.state.point_ready and "1" or "0")
		.. COOP_GS .. coop_enc_records(out.avail, COOP_AVAIL_FIELDS)
	local part_b = head .. coop_enc_records(out.accepted, COOP_ACCEPTED_FIELDS)
	pcall(function()
		coop_net.send("ordsnapa", part_a)
		coop_net.send("ordsnapb", part_b)
	end)
end

-- HOST: every known client gets its snapshot (the board changed)
function impl.coop_push_all()
	local keys = {}
	for key, _ in pairs(coop_players) do
		if key ~= coop_host_key then table.insert(keys, key) end
	end
	for _, key in ipairs(keys) do
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_send_snapshot(key, obj)
	end
end

-- HOST: the orders of the clients expire like the orders of the host (the payment of the clients is a later step)
function impl.coop_maintain_remote(now)
	local changed = false
	local keys = {}
	for key, _ in pairs(coop_players) do
		if key ~= coop_host_key then table.insert(keys, key) end
	end
	for _, key in ipairs(keys) do
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_run_as(key, obj, function()
			if impl.fail_expired(now) then changed = true end
		end)
	end
	return changed
end

-- HOST: called from coop_net when a client opens its orders tab
function coop_on_request(actor_id)
	if alife() == nil or not db.actor then return end
	initialize_state()
	if not state_loaded then return end
	local obj = level.object_by_id(tonumber(actor_id) or -1)
	local key = impl.coop_key_of(obj)
	if not key or key == coop_host_key then return end
	impl.coop_track(key, obj)
	impl.coop_send_snapshot(key, obj)
end

-- HOST: called from coop_net when a client takes a slot of the board
function coop_on_accept(actor_id, payload)
	if alife() == nil or not db.actor then return end
	initialize_state()
	if not state_loaded then return end
	local obj = level.object_by_id(tonumber(actor_id) or -1)
	local key = impl.coop_key_of(obj)
	if not key or key == coop_host_key then return end
	impl.coop_track(key, obj)
	local slot = tonumber(payload)
	local accepted = false
	impl.coop_run_as(key, obj, function() accepted = accept_order(slot) end)
	if not accepted then impl.coop_send_snapshot(key, obj) end -- a refused request: show the real board
end

-- CLIENT: the last snapshot of the host
local coop_cli = { state = nil, avail = {}, accepted = {}, asked_at = nil, refreshing = false }

function impl.coop_client_ask()
	if coop_cli.refreshing then return end
	local now = time_global()
	if coop_cli.asked_at and now - coop_cli.asked_at < COOP_ASK_AGAIN_MS then return end
	coop_cli.asked_at = now
	pcall(function() coop_net.send_host("ordreq", "") end)
end

function impl.coop_client_state()
	impl.coop_client_ask()
	return coop_cli.state or { active = 0, limit = ACTIVE_LIMIT, point_ready = false }
end

function impl.coop_client_avail()
	impl.coop_client_ask()
	return coop_cli.avail
end

function impl.coop_client_accepted()
	impl.coop_client_ask()
	return coop_cli.accepted
end

function impl.coop_client_accept(slot_index)
	local slot = tonumber(slot_index)
	if not slot then return false end
	pcall(function() coop_net.send_host("ordacc", tostring(slot)) end)
	return true
end

-- CLIENT: called from coop_net (part "a" = the board, "b" = the accepted orders)
function coop_on_snapshot(part, payload)
	if alife() ~= nil or not db.actor then return end
	local key, body = string.match(payload or "", "^([^\29]*)\29(.*)$")
	if not key or key ~= impl.coop_key_of(db.actor) then return end
	if part == "a" then
		local head, list = string.match(body, "^([^\29]*)\29(.*)$")
		local active_s, limit_s, ready_s = string.match(head or "", "^(%d+),(%d+),(%d)$")
		coop_cli.state = {
			active = tonumber(active_s) or 0,
			limit = tonumber(limit_s) or ACTIVE_LIMIT,
			point_ready = (ready_s == "1")
		}
		coop_cli.avail = coop_dec_records(list, COOP_AVAIL_FIELDS)
	else
		coop_cli.accepted = coop_dec_records(body, COOP_ACCEPTED_FIELDS)
	end
	coop_cli.refreshing = true
	pcall(refresh_ui)
	coop_cli.refreshing = false
end

-- CLIENT: a text of the host for this player
function coop_on_message(payload)
	if alife() ~= nil or not db.actor then return end
	local key, text = string.match(payload or "", "^([^\29]*)\29(.*)$")
	if not key or key ~= impl.coop_key_of(db.actor) then return end
	if news_manager and news_manager.send_tip then
		news_manager.send_tip(db.actor, text, nil, nil, nil, nil)
	end
end

class "lz_nm_order_dropbox_binder" (object_binder)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files13 'lz_orders.script (personal orders): hunk 24/24 (end block: coop_run_as, snapshots, handlers)' $n $o $n

# Edit 14: delivery at a dropbox and the payment for a client (the same active copy of lz_orders as edit 13; it applies after it, in memory, on a fresh install too).
$files14 = $files13
$o = @'
local coop_remote_actor = nil -- that player actor object (host side)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local coop_remote_actor = nil -- that player actor object (host side)
local coop_remote_box = nil   -- COOP: the dropbox (object id) the client looked at when it pressed the use key (host side, only while its delivery runs)
local COOP_DELIVER_DISTANCE_SQR = 36 -- COOP: a client may deliver at most (USE_DISTANCE + 3) meters from the box (the host checks it by itself)

-- COOP: a line in userdata\logs\coop_lua.log (the printf of this script does not reach any log file)
function impl.coop_log(text)
	pcall(function()
		local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
		if f then f:write(tostring(text) .. "\n") f:close() end
	end)
end

-- COOP: whose inventory the order logic reads: the actor object the host acts for, or the host actor. A remote player without an actor object
-- (dead, away) gives nil, so the inventory of the host is never used for a client.
function impl.coop_owner()
	if coop_remote_key then return coop_remote_actor end
	return db.actor
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 1/12 (registry: coop_remote_box, coop_log, coop_owner)' $n $o $n
$o = @'
	printf("[coop-orders] host player key = %s", tostring(coop_host_key))
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	printf("[coop-orders] host player key = %s", tostring(coop_host_key))
	impl.coop_log("[coop-orders] host player key = " .. tostring(coop_host_key))
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 2/12 (host key line to coop_lua.log)' $n $o $n
$o = @'
local function equipped_ids()
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function equipped_ids()
	local result = {}
	local owner = impl.coop_owner() -- COOP: the inventory of the player the host acts for (never the host inventory for a client)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 3/12 (equipped_ids owner)' $n $o $n
$o = @'
local function collect_eligible_items()
	local result = {}
	local owner = coop_remote_actor or db.actor -- COOP: the inventory of the player the host acts for
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function collect_eligible_items()
	local result = {}
	local owner = impl.coop_owner() -- COOP: the inventory of the player the host acts for (never the host inventory for a client)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 4/12 (collect_eligible_items owner)' $n $o $n
$o = @'
		if now >= order.payment_at then
			local entry = template_for(order.template_id)
			if entry then
				local reward = impl.order_reward(order, entry)
				db.actor:give_money(reward)
				if game_stats and game_stats.money_quest_update then game_stats.money_quest_update(reward) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if now >= order.payment_at and coop_remote_key and not coop_remote_actor then
			-- COOP: the player is dead or away: the payment waits for a living actor, the next try is in 30 game seconds
			order.payment_retry_at = now + 30
		elseif now >= order.payment_at then
			local entry = template_for(order.template_id)
			if entry then
				local reward = impl.order_reward(order, entry)
				local payee = coop_remote_actor or db.actor -- COOP: the money goes to the player who delivered (the engine GiveMoney pays a client actor on the host)
				payee:give_money(reward)
				if not coop_remote_key and game_stats and game_stats.money_quest_update then game_stats.money_quest_update(reward) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 5/12 (pay_due_orders: pay the player who delivered)' $n $o $n
$o = @'
		if order.payment_at and (not result or order.payment_at < result) then result = order.payment_at end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		local pay_at = order.payment_retry_at or order.payment_at -- COOP: an unpaid order of an absent player is checked every 30 game seconds, not every update
		if pay_at and (not result or pay_at < result) then result = pay_at end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 6/12 (find_next_state_check: payment_retry_at)' $n $o $n
$o = @'
	xr_effects.scenario_autosave(db.actor, nil, {"st_save_lz_order_completed"})
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if not coop_remote_key then -- COOP: no autosave of the host for the delivery of a client
		xr_effects.scenario_autosave(db.actor, nil, {"st_save_lz_order_completed"})
	end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 7/12 (deliver_order: no host autosave for a client)' $n $o $n
$o = @'
local function dropbox_at_crosshair()
	if not db.actor or level.get_target_dist() > USE_DISTANCE then return nil end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function dropbox_at_crosshair()
	if coop_remote_key then -- COOP: the host acts for a client: the box is the one the client looked at (its id came with the request); the host checks it
		local owner = coop_remote_actor
		if not owner or not coop_remote_box then return nil end
		for point_id, _ in pairs(drop_points) do
			local point = point_object(point_id, false)
			if point and point.id == coop_remote_box then
				if point.position then
					local at = owner:position()
					local dx = at.x - point.position.x
					local dy = at.y - point.position.y
					local dz = at.z - point.position.z
					if dx * dx + dy * dy + dz * dz > COOP_DELIVER_DISTANCE_SQR then return nil end
				end
				local box_id = coop_remote_box
				return { id = function() return box_id end }
			end
		end
		return nil
	end
	if not db.actor or level.get_target_dist() > USE_DISTANCE then return nil end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 8/12 (dropbox_at_crosshair: remote branch)' $n $o $n
$o = @'
function try_deliver_at_dropbox()
	initialize_state()
	local box = dropbox_at_crosshair()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function try_deliver_at_dropbox()
	if alife() == nil then return impl.coop_client_deliver() end -- COOP: a coop client asks the host to deliver
	initialize_state()
	local box = dropbox_at_crosshair()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 9/12 (try_deliver_at_dropbox: client branch)' $n $o $n
$o = @'
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_send_snapshot(key, obj)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		local obj = impl.coop_actor_of(key) -- COOP: the living actor object of the player (nil when dead or away)
		impl.coop_send_snapshot(key, obj)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 10/12 (coop_push_all: coop_actor_of)' $n $o $n
$o = @'
		local lists = coop_players[key]
		local obj = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
		impl.coop_run_as(key, obj, function()
			if impl.fail_expired(now) then changed = true end
		end)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		local obj = impl.coop_actor_of(key) -- COOP: the living actor object of the player (nil when dead or away)
		impl.coop_run_as(key, obj, function()
			if impl.fail_expired(now) then changed = true end
			if impl.pay_due_orders(now) then changed = true end -- COOP: the payment of the delivered orders of a client
		end)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 11/12 (coop_maintain_remote: payment)' $n $o $n
$o = @'
class "lz_nm_order_dropbox_binder" (object_binder)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- HOST: the living actor object of the player by its key; nil when the player is dead or away. The id changes at every respawn, the name does not.
function impl.coop_actor_of(key)
	local found = nil
	pcall(function() found = level.object(key) end)
	if found and impl.coop_key_of(found) == key and found:alive() then return found end
	local lists = coop_players[key]
	local tracked = lists and lists.actor_id and level.object_by_id(lists.actor_id) or nil
	if tracked and impl.coop_key_of(tracked) == key and tracked:alive() then return tracked end
	return nil
end

-- CLIENT: is this game object a dropbox of the orders (the section, or the place of one of the points)
function impl.coop_is_dropbox_object(object)
	if object:section() == "lz_nm_order_dropbox" then return true end
	local at = object:position()
	for _, point in pairs(drop_points) do
		if point.position then
			local dx = at.x - point.position[1]
			local dy = at.y - point.position[2]
			local dz = at.z - point.position[3]
			if dx * dx + dy * dy + dz * dz <= 4 then return true end
		end
	end
	return false
end

-- CLIENT: the use key at a dropbox: the host checks the items, takes them from the inventory of this player and pays later
local COOP_DELIVER_AGAIN_MS = 700
local coop_deliver_sent_at = nil
function impl.coop_client_deliver()
	if not db.actor then return false end
	local ok, box = pcall(function()
		if level.get_target_dist() > USE_DISTANCE then return nil end
		local object = level.get_target_obj()
		if object and impl.coop_is_dropbox_object(object) then return object end
		return nil
	end)
	if not ok or not box then return false end
	local now = time_global()
	if coop_deliver_sent_at and now - coop_deliver_sent_at < COOP_DELIVER_AGAIN_MS then return true end
	coop_deliver_sent_at = now
	pcall(function() coop_net.send_host("ordput", tostring(box:id())) end)
	return true
end

-- HOST: called from coop_net when a client pressed the use key at a dropbox (payload = the object id of the box)
function coop_on_deliver(actor_id, payload)
	if alife() == nil or not db.actor then return end
	initialize_state()
	if not state_loaded then return end
	local obj = level.object_by_id(tonumber(actor_id) or -1)
	local key = impl.coop_key_of(obj)
	if not key or key == coop_host_key then return end
	impl.coop_track(key, obj)
	local box_id = tonumber(payload)
	if not box_id then return end
	local before = #coop_players[key].pending
	local handled = false
	coop_remote_box = box_id
	impl.coop_run_as(key, obj, function() handled = try_deliver_at_dropbox() end)
	coop_remote_box = nil
	local after = #coop_players[key].pending
	impl.coop_log(string.format("[coop-orders] deliver key=%s box=%s handled=%s pending %d -> %d", tostring(key), tostring(box_id), tostring(handled), before, after))
	if after ~= before then
		impl.coop_push_all() -- the dropbox is on cooldown now: every board changes
	else
		impl.coop_send_snapshot(key, obj) -- the progress of the items changed for this player
	end
end

class "lz_nm_order_dropbox_binder" (object_binder)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain $files14 'lz_orders.script (delivery + payment of a client): hunk 12/12 (end block: coop_actor_of, client delivery, coop_on_deliver)' $n $o $n

# Edit 15: the tasks and the dropbox tip of a client (the same active copy of lz_orders; it applies after edit 14).
$files15 = $files13
$o = @'
local COOP_NUMBER_FIELDS = { slot = true, sort_time = true }
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local COOP_TASK_FIELDS = { "id", "title", "descr", "point" } -- COOP: the native task of an order; the client makes the task itself (the task manager is per machine)
local COOP_TASKS_MAX_BYTES = 6800
local COOP_NUMBER_FIELDS = { slot = true, sort_time = true }
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 1/5 (task record fields)' $n $o $n
$o = @'
		out.accepted = get_accepted_orders()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		out.accepted = get_accepted_orders()
		out.tasks = impl.coop_task_records()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 2/5 (snapshot: collect the tasks)' $n $o $n
$o = @'
		coop_net.send("ordsnapb", part_b)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		coop_net.send("ordsnapb", part_b)
		if out.tasks then coop_net.send("ordtasks", impl.coop_tasks_payload(head, out.tasks)) end -- COOP: after the parts above: the client already knows which orders are delivered
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 3/5 (snapshot: send the tasks)' $n $o $n
$o = @'
local coop_cli = { state = nil, avail = {}, accepted = {}, asked_at = nil, refreshing = false }
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local coop_cli = { state = nil, avail = {}, accepted = {}, asked_at = nil, refreshing = false, task_records = nil, tasks = {}, task_sync_at = nil, tick_at = nil }
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 4/5 (client state: tasks)' $n $o $n
$o = @'
-- HOST: the living actor object of the player by its key; nil when the player is dead or away. The id changes at every respawn, the name does not.
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- HOST: the native tasks of the player (read in the context of that player, see coop_run_as). The text is made on the host.
function impl.coop_task_records()
	local list = {}
	for _, order in ipairs(active) do
		local entry = template_for(order.template_id)
		if entry then
			table.insert(list, { id = order.id, title = order_title(entry), descr = task_description(order), point = order.point_id })
		end
	end
	return list
end

-- HOST: the message of the tasks (the player key + the records). Too long for the channel: the titles only.
function impl.coop_tasks_payload(head, list)
	local payload = head .. coop_enc_records(list, COOP_TASK_FIELDS)
	if #payload > COOP_TASKS_MAX_BYTES then
		for _, row in ipairs(list) do row.descr = "" end
		payload = head .. coop_enc_records(list, COOP_TASK_FIELDS)
	end
	return payload
end

-- CLIENT: which point of the orders a game object stands on (by its place), nil if none
function impl.coop_point_of_object(object)
	local at = object:position()
	for point_id, point in pairs(drop_points) do
		if point.position then
			local dx = at.x - point.position[1]
			local dy = at.y - point.position[2]
			local dz = at.z - point.position[3]
			if dx * dx + dy * dy + dz * dz <= 4 then return point_id end
		end
	end
	return nil
end

-- CLIENT: make, keep and close the native tasks of this player as the host described them (same task data as the solo give_native_task, without the map location:
-- the marker of a dropbox needs the box object, which a client has only near it)
function impl.coop_client_sync_tasks()
	local records = coop_cli.task_records
	if not records or not db.actor then return end
	local want = {}
	for _, rec in ipairs(records) do
		want[rec.id] = true
		if not db.actor:get_task(rec.id, true) then
			local game_task = CGameTask()
			game_task:set_id(rec.id)
			game_task:set_type(task.additional)
			game_task:set_title(rec.title)
			game_task:set_description(rec.descr)
			game_task:set_priority(1)
			game_task:set_icon_name("ui_pda2_mtask_overlay")
			db.actor:give_task(game_task, 0, false, 0)
		end
		coop_cli.tasks[rec.id] = true
	end
	-- an order that is no more active: delivered (it waits for the payment in the accepted list) = completed, otherwise it expired = failed
	local delivered = {}
	for _, row in ipairs(coop_cli.accepted or {}) do
		if row.pending then delivered[row.id] = true end
	end
	for id, _ in pairs(coop_cli.tasks) do
		if not want[id] then
			if db.actor:get_task(id, true) then
				db.actor:set_task_state(delivered[id] and task.completed or task.fail, id)
			end
			coop_cli.tasks[id] = nil
		end
	end
end

-- CLIENT: the tip of the dropbox in the crosshair: "use" if this player has an order for this point, else "no orders" (the host sets this tip on its own box objects)
function impl.coop_client_tip()
	if level.get_target_dist() > 6.0 then return end
	local object = level.get_target_obj()
	if not object or object:section() ~= "lz_nm_order_dropbox" then return end
	local point_id = impl.coop_point_of_object(object)
	if not point_id then return end
	local has_order = false
	for _, rec in ipairs(coop_cli.task_records or {}) do
		if rec.point == point_id then has_order = true break end
	end
	object:set_tip_text(translate(has_order and "lz_order_dropbox_use" or "lz_order_dropbox_empty"))
end

-- CLIENT: called from coop_net when the host sent the tasks of this player
function coop_on_tasks(payload)
	if alife() ~= nil or not db.actor then return end
	local key, body = string.match(payload or "", "^([^\29]*)\29(.*)$")
	if not key or key ~= impl.coop_key_of(db.actor) then return end
	coop_cli.task_records = coop_dec_records(body, COOP_TASK_FIELDS)
	local ok, err = pcall(impl.coop_client_sync_tasks)
	if not ok then impl.coop_log("[coop-orders] client tasks failed: " .. tostring(err)) end
end

-- CLIENT: called every update of the local actor (coop_actor.script); throttled here
local COOP_CLIENT_TICK_MS = 250
local COOP_TASK_SYNC_MS = 2000
function coop_client_update()
	if alife() ~= nil or not db.actor then return end
	local now = time_global()
	if coop_cli.tick_at and now - coop_cli.tick_at < COOP_CLIENT_TICK_MS then return end
	coop_cli.tick_at = now
	if not coop_cli.task_records then impl.coop_client_ask() end -- the first answer fills the tasks even if the PDA is never opened
	if not coop_cli.task_sync_at or now - coop_cli.task_sync_at >= COOP_TASK_SYNC_MS then
		coop_cli.task_sync_at = now
		local ok, err = pcall(impl.coop_client_sync_tasks)
		if not ok and not coop_cli.sync_err then
			coop_cli.sync_err = true
			impl.coop_log("[coop-orders] client task sync failed: " .. tostring(err))
		end
	end
	local ok, err = pcall(impl.coop_client_tip)
	if not ok and not coop_cli.tip_err then
		coop_cli.tip_err = true
		impl.coop_log("[coop-orders] client dropbox tip failed: " .. tostring(err))
	end
end

-- HOST: the living actor object of the player by its key; nil when the player is dead or away. The id changes at every respawn, the name does not.
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files15 'lz_orders.script (tasks + tip of a client): hunk 5/5 (end block: tasks and tip of a client)' $n $o $n

# Edit 16: the map mark of a dropbox on a client (by the coordinates of the point; needs the engine functions level.map_add_user_spot/map_remove_user_spot/map_has_user_spot).
# ADDITIVE: one hunk at the very end of lz_orders.script, nothing of the text of edits 13-15 is changed (their markers stay valid).
$files16 = $files13
$o = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end

-- COOP: personal orders, step 5b. CLIENT: the map mark of a dropbox that has orders of this player. The host marks the box OBJECT (refresh_point_markers);
-- a client has no A-Life and a mark bound to an object is actual there only while the object is online, so a far dropbox would get no mark. The client puts
-- the mark by the COORDINATES of the point (the engine functions level.map_add_user_spot / map_remove_user_spot / map_has_user_spot; with an xrGame.dll
-- that has no such functions there are no marks and everything else works as before).
function impl.coop_client_sync_marks()
	local marks = coop_cli.marks
	if not marks then
		marks = {}
		coop_cli.marks = marks
	end
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local counts = {}
	for _, rec in ipairs(coop_cli.task_records or {}) do
		if rec.point and rec.point ~= "" then counts[rec.point] = (counts[rec.point] or 0) + 1 end
	end
	local here = level.name()
	for point_id, count in pairs(counts) do
		local mark = marks[point_id]
		if mark and (mark.count ~= count or not level.map_has_user_spot(ORDER_SPOT, mark.id)) then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
			mark = nil
		end
		local point = drop_points[point_id]
		if not mark and point and point.position and point.level == here then
			local hint = string.format(translate("lz_order_map_hint"), count, point_name(point_id))
			local spot_id = level.map_add_user_spot(ORDER_SPOT, here, point.position[1], point.position[2], point.position[3], hint)
			if spot_id and spot_id ~= 65535 then marks[point_id] = { id = spot_id, count = count } end
		end
	end
	for point_id, mark in pairs(marks) do
		if not counts[point_id] then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
		end
	end
end

-- CLIENT: the marks follow the tasks (the same moments: a new answer of the host and the periodic check)
impl.coop_client_sync_tasks_base = impl.coop_client_sync_tasks
function impl.coop_client_sync_tasks()
	impl.coop_client_sync_tasks_base()
	impl.coop_client_sync_marks()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralChain17 $files16 'lz_orders.script (map mark of a client): hunk 1/1 (end block: the map mark of a dropbox on a client (at the end of the file))' $n $o $n

# Edit 17: the map mark of an order on a client is bound to its TASK (the way the host has it in solo). It REPLACES the block of edit 16 (old = that whole block);
# needs the engine change in GameTask.cpp (a task binds an existing user-defined mark) on top of the functions of edit 16.
$files17 = $files13
$o = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end

-- COOP: personal orders, step 5b. CLIENT: the map mark of a dropbox that has orders of this player. The host marks the box OBJECT (refresh_point_markers);
-- a client has no A-Life and a mark bound to an object is actual there only while the object is online, so a far dropbox would get no mark. The client puts
-- the mark by the COORDINATES of the point (the engine functions level.map_add_user_spot / map_remove_user_spot / map_has_user_spot; with an xrGame.dll
-- that has no such functions there are no marks and everything else works as before).
function impl.coop_client_sync_marks()
	local marks = coop_cli.marks
	if not marks then
		marks = {}
		coop_cli.marks = marks
	end
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local counts = {}
	for _, rec in ipairs(coop_cli.task_records or {}) do
		if rec.point and rec.point ~= "" then counts[rec.point] = (counts[rec.point] or 0) + 1 end
	end
	local here = level.name()
	for point_id, count in pairs(counts) do
		local mark = marks[point_id]
		if mark and (mark.count ~= count or not level.map_has_user_spot(ORDER_SPOT, mark.id)) then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
			mark = nil
		end
		local point = drop_points[point_id]
		if not mark and point and point.position and point.level == here then
			local hint = string.format(translate("lz_order_map_hint"), count, point_name(point_id))
			local spot_id = level.map_add_user_spot(ORDER_SPOT, here, point.position[1], point.position[2], point.position[3], hint)
			if spot_id and spot_id ~= 65535 then marks[point_id] = { id = spot_id, count = count } end
		end
	end
	for point_id, mark in pairs(marks) do
		if not counts[point_id] then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[point_id] = nil
		end
	end
end

-- CLIENT: the marks follow the tasks (the same moments: a new answer of the host and the periodic check)
impl.coop_client_sync_tasks_base = impl.coop_client_sync_tasks
function impl.coop_client_sync_tasks()
	impl.coop_client_sync_tasks_base()
	impl.coop_client_sync_marks()
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function bind_dropbox(object)
	object:bind_object(lz_nm_order_dropbox_binder(object))
end

-- COOP: personal orders, step 5b. CLIENT: the map mark of an order is bound to its task (the way it is on the host in solo: the mark opens the text of the task).
-- The host marks the box OBJECT; a client has no A-Life and a mark bound to an object is actual there only while the object is online, so a far dropbox
-- would get no mark. The client makes a mark by the COORDINATES of the point (the engine functions level.map_add_user_spot / map_remove_user_spot /
-- map_has_user_spot) and binds its task to it (CGameTask:change_map_location; the engine binds a task to an existing user-defined mark of the same
-- type and id). With an xrGame.dll that has no such functions there are no marks and everything else works as before.
function impl.coop_client_sync_marks()
	local marks = coop_cli.marks
	if not marks then
		marks = {}
		coop_cli.marks = marks
	end
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local here = level.name()
	local want = {}
	for _, rec in ipairs(coop_cli.task_records or {}) do
		want[rec.id] = true
		local mark = marks[rec.id]
		if mark and not level.map_has_user_spot(ORDER_SPOT, mark.id) then
			marks[rec.id] = nil
			mark = nil
		end
		local point = drop_points[rec.point]
		local game_task = db.actor:get_task(rec.id, true)
		if not mark and game_task and point and point.position and point.level == here then
			local spot_id = level.map_add_user_spot(ORDER_SPOT, here, point.position[1], point.position[2], point.position[3], "")
			if spot_id and spot_id ~= 65535 then
				marks[rec.id] = { id = spot_id }
				game_task:change_map_location(ORDER_SPOT, spot_id)
			end
		end
	end
	for order_id, mark in pairs(marks) do
		if not want[order_id] then
			level.map_remove_user_spot(ORDER_SPOT, mark.id)
			marks[order_id] = nil
		end
	end
end

-- CLIENT: the marks follow the tasks (the same moments: a new answer of the host and the periodic check)
impl.coop_client_sync_tasks_base = impl.coop_client_sync_tasks
function impl.coop_client_sync_tasks()
	impl.coop_client_sync_tasks_base()
	impl.coop_client_sync_marks()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files17 'lz_orders.script (map mark bound to the task): hunk 1/1 (end block: the mark of an order bound to its task (replaces the block of edit 16))' $n $o $n

# Edit 18: SHARED RADIO BEACONS, step 1 (lz_nm_beacons.script, the active copy in ixr_addons\zz_main since dev.132). The list of the host is the list of all players: the host sends it
# (coop_net tag bcnlist), a client shows it in the Direction Finder tab, puts the map marks by the coordinates and asks the host to rename or destroy a beacon.
# ADDITIVE: one block at the very end of the file, nothing of the text of the mod is changed (the functions are wrapped).
$filesBeacons = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\lz_nm_beacons.script'))
$o = @'
		core.message(knife_hits >= 2 and "lz_nm_beacon_deactivated" or
			"lz_nm_beacon_destroyed")
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		core.message(knife_hits >= 2 and "lz_nm_beacon_deactivated" or
			"lz_nm_beacon_destroyed")
	end
end

-- COOP: shared radio beacons, step 1 (the list, the map marks, rename and destroy by a client). The beacon list is the list of the HOST hero (it is in the save of the
-- host); in a coop session it is the list of ALL players. The host sends it to the clients (coop_net tag bcnlist); a client shows it in the Direction Finder tab,
-- puts the map marks by the COORDINATES (the engine functions level.map_add_user_spot / map_remove_user_spot / map_has_user_spot: a client has no A-Life, so a mark
-- bound to a far object would never be actual there) and asks the host to rename or destroy a beacon (bcnren, bcndel). Additive: the functions above are wrapped, nothing
-- of the text above is changed; no new file-level locals (the state lives in impl). Without coop_net everything works as before.
function impl.coop_beacon_log(text)
	pcall(function()
		local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
		if f then f:write(tostring(text) .. "\n") f:close() end
	end)
end

function impl.coop_beacon_tip(text)
	if db.actor and news_manager and news_manager.send_tip then
		news_manager.send_tip(db.actor, text, nil, nil, nil, nil)
	end
end

-- HOST: the list as one text: id, name, x, y, z of every beacon that exists (fields \29, records \30; the names have no control characters)
function impl.coop_list_payload()
	if not db.actor then return nil end
	local out = {}
	for _, id in ipairs(impl.ensure_beacon_ids_discovered()) do
		local object = alife():object(id, true)
		if object then
			local p = object.position
			table.insert(out, string.format("%d\29%s\29%.2f\29%.2f\29%.2f", id, get_beacon_name(id), p.x, p.y, p.z))
		end
	end
	return table.concat(out, "\30")
end

-- HOST: called every update with the other marker work (see update_marker below). The list goes to the clients when it changed, when a client asked
-- and every 15 seconds (a client that came later has nothing otherwise).
function impl.coop_host_tick(now)
	local host = impl.coop_host
	if not host then
		host = { sent_at = 0, next_at = 0 }
		impl.coop_host = host
	end
	if now < host.next_at then return end
	host.next_at = now + 1000
	local payload = impl.coop_list_payload()
	if payload == nil then return end
	if host.force or payload ~= host.last or now - host.sent_at >= 15000 then
		host.force = nil
		host.last = payload
		host.sent_at = now
		coop_net.send("bcnlist", payload)
	end
end

function impl.coop_host_resend()
	local host = impl.coop_host
	if host then
		host.force = true
		host.next_at = 0
	end
end

impl.coop_base_update_marker = update_marker
function update_marker(now)
	if alife() == nil then return end
	impl.coop_base_update_marker(now)
	local ok, err = pcall(impl.coop_host_tick, now)
	if not ok and not impl.coop_host_err then
		impl.coop_host_err = true
		impl.coop_beacon_log("[coop-beacons] host tick failed: " .. tostring(err))
	end
end

-- HOST: coop_net handlers (a client asks for the list / renames / destroys a beacon)
function coop_on_list_request(actor_id)
	if alife() == nil or not db.actor then return end
	impl.coop_host_resend()
end

function coop_on_rename(actor_id, payload)
	if alife() == nil or not db.actor then return end
	local id_s, name = string.match(payload or "", "^(%d+)\29(.*)$")
	local id = tonumber(id_s)
	if not id or not impl.has_beacon_id(id) or not alife():object(id, true) then return end
	set_beacon_name(id, name)
	impl.coop_host_resend()
end

function coop_on_destroy(actor_id, payload)
	if alife() == nil or not db.actor then return end
	local id = tonumber(payload)
	if not id or not impl.has_beacon_id(id) then return end
	destroy_beacon_confirmed(id)
	impl.coop_host_resend()
end

-- A beacon was destroyed on the host (by the host or by a client): every client gets the same message
impl.coop_base_destroy = destroy_beacon_confirmed
function destroy_beacon_confirmed(id)
	if alife() == nil then
		-- CLIENT: the host destroys it (rename and destroy run where the A-Life is)
		pcall(function() coop_net.send_host("bcndel", tostring(tonumber(id) or "")) end)
		return true
	end
	local done = impl.coop_base_destroy(id)
	if done then
		pcall(function() coop_net.send("bcnmsg", "lz_nm_beacon_destroy_complete") end)
		impl.coop_host_resend()
	end
	return done
end

-- CLIENT: the state of this machine
function impl.coop_cli()
	local cli = impl.coop_client
	if not cli then
		cli = { list = {}, marks = {}, raw = nil, loaded = false }
		impl.coop_client = cli
	end
	return cli
end

-- CLIENT: called from coop_net with the list of the host
function coop_on_list(payload)
	if alife() ~= nil or not db.actor then return end
	payload = payload or ""
	local cli = impl.coop_cli()
	cli.loaded = true
	if cli.raw == payload then return end
	cli.raw = payload
	local list = {}
	for rec in string.gmatch(payload .. "\30", "([^\30]*)\30") do
		local id_s, name, x, y, z = string.match(rec, "^(%d+)\29([^\29]*)\29(%-?[%d%.]+)\29(%-?[%d%.]+)\29(%-?[%d%.]+)$")
		if id_s then
			table.insert(list, { id = tonumber(id_s), name = name, x = tonumber(x), y = tonumber(y), z = tonumber(z) })
		end
	end
	cli.list = list
	cli.sync_at = nil -- the marks are made by the next tick
	if lz_new_mechanics_pda and lz_new_mechanics_pda.refresh_beacon_ui then pcall(lz_new_mechanics_pda.refresh_beacon_ui) end
end

-- CLIENT: a text of the host (the id of a string of the game; it is translated here, in the language of this player)
function coop_on_message(payload)
	if alife() ~= nil or not db.actor then return end
	if payload and payload ~= "" then core.message(payload) end
end

-- CLIENT: the beacons as the tab wants them (the distance and the cost from the position of this player)
function impl.coop_client_beacons()
	local result = {}
	if not db.actor then return result end
	local position = db.actor:position()
	for _, b in ipairs(impl.coop_cli().list) do
		local dx, dy, dz = b.x - position.x, b.y - position.y, b.z - position.z
		local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
		local hours, damage = impl.travel_cost(distance)
		local ok, adjusted = pcall(impl.belt_adjusted_travel_damage, damage)
		if not ok then adjusted = damage end
		table.insert(result, {
			id = b.id,
			name = b.name,
			distance = math.floor(distance + 0.5),
			hours = hours,
			damage = math.floor(adjusted * 10000 + 0.5) / 100,
			same_level = true
		})
	end
	return result
end

impl.coop_base_get_beacons = get_beacons
function get_beacons()
	if alife() ~= nil then return impl.coop_base_get_beacons() end
	return impl.coop_client_beacons()
end

impl.coop_base_get_name = get_beacon_name
function get_beacon_name(id)
	if alife() ~= nil then return impl.coop_base_get_name(id) end
	id = tonumber(id)
	for _, b in ipairs(impl.coop_cli().list) do
		if b.id == id then return b.name end
	end
	return game.translate_string("lz_nm_beacon_name")
end

impl.coop_base_set_name = set_beacon_name
function set_beacon_name(id, name)
	if alife() ~= nil then return impl.coop_base_set_name(id, name) end
	id = tonumber(id)
	name = impl.normalize_beacon_name(name)
	if not id or not name then return false end
	pcall(function() coop_net.send_host("bcnren", tostring(id) .. "\29" .. name) end)
	-- the tab shows the new name at once; the host confirms it with the next list
	for _, b in ipairs(impl.coop_cli().list) do
		if b.id == id then b.name = name end
	end
	return true
end

impl.coop_base_show_on_map = show_beacon_on_map
function show_beacon_on_map(id)
	if alife() ~= nil then return impl.coop_base_show_on_map(id) end
	local mark = impl.coop_cli().marks[tonumber(id)]
	if not mark then return false end
	local pda_menu = ActorMenu and ActorMenu.get_pda_menu and ActorMenu.get_pda_menu() or nil
	if not pda_menu or not pda_menu.FocusMapSpot then return false end
	return pda_menu:FocusMapSpot(mark.id, BEACON_SPOT)
end

-- CLIENT: placing a beacon from the inventory of a client is the next step; until then a clear message instead of a script error
impl.coop_base_place_beacon = place_beacon
function place_beacon(item)
	if alife() ~= nil then return impl.coop_base_place_beacon(item) end
	impl.coop_beacon_tip("Co-op: a client cannot place a radio beacon yet.")
	return false
end

-- CLIENT: one map mark per beacon, by the coordinates, with the same hint as on the host (name, distance, time, wear). A new hint = a new mark (as on the host).
function impl.coop_client_sync_marks()
	local cli = impl.coop_cli()
	if not db.actor then return end
	if not level.map_add_user_spot or not level.map_remove_user_spot or not level.map_has_user_spot then return end
	local position = db.actor:position()
	local here = level.name()
	local want = {}
	for _, b in ipairs(cli.list) do
		want[b.id] = true
		local dx, dy, dz = b.x - position.x, b.y - position.y, b.z - position.z
		local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
		local hours, damage = impl.travel_cost(distance)
		local ok, adjusted = pcall(impl.belt_adjusted_travel_damage, damage)
		if not ok then adjusted = damage end
		local hint = string.format(
			game.translate_string("lz_nm_beacon_map_hint"),
			beacon_name_for_utf8(b.name), math.floor(distance + 0.5),
			format_beacon_travel_time(hours), math.floor(adjusted * 10000 + 0.5) / 100
		)
		local mark = cli.marks[b.id]
		if mark and not level.map_has_user_spot(BEACON_SPOT, mark.id) then
			cli.marks[b.id] = nil
			mark = nil
		end
		if mark and mark.hint ~= hint then
			level.map_remove_user_spot(BEACON_SPOT, mark.id)
			cli.marks[b.id] = nil
			mark = nil
		end
		if not mark then
			local spot_id = level.map_add_user_spot(BEACON_SPOT, here, b.x, b.y, b.z, hint)
			if spot_id and spot_id ~= 65535 then cli.marks[b.id] = { id = spot_id, hint = hint } end
		end
	end
	for beacon_id, mark in pairs(cli.marks) do
		if not want[beacon_id] then
			level.map_remove_user_spot(BEACON_SPOT, mark.id)
			cli.marks[beacon_id] = nil
		end
	end
end

-- CLIENT: called from coop_actor.script every frame of the local actor
function coop_client_update()
	if alife() ~= nil or not db.actor then return end
	local cli = impl.coop_cli()
	local now = time_global()
	-- the beacon marks follow the Locations filter of the map as on the host (the function has its own 100 ms throttle)
	if impl.sync_beacon_location_filter then pcall(impl.sync_beacon_location_filter, now) end
	if cli.tick_at and now - cli.tick_at < 500 then return end
	cli.tick_at = now
	if not cli.loaded and (not cli.asked_at or now - cli.asked_at >= 3000) then
		cli.asked_at = now
		pcall(function() coop_net.send_host("bcnreq", "") end)
	end
	if not cli.sync_at or now - cli.sync_at >= 2000 then
		cli.sync_at = now
		local ok, err = pcall(impl.coop_client_sync_marks)
		if not ok and not cli.sync_err then
			cli.sync_err = true
			impl.coop_beacon_log("[coop-beacons] client marks failed: " .. tostring(err))
		end
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 1): hunk 1/1 (end block: list, marks, rename, destroy)' '-- COOP: shared radio beacons, step 1 (the list, the map marks, rename and destroy by a client).' $o $n

# Edit 19: ~pf-travel/pf_travel.script: the journey of a beacon on a client (no A-Life) gives a clear message instead of a script error (the group journey is a later step).
$filesTravel = @((Join-Path $GameDir 'ixr_addons\~pf-travel\scripts\pf_travel.script'))
$o = @'
function begin(id)
    if state.trip or not db.actor or not db.actor:alive() or impl.overloaded() then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function begin(id)
    -- COOP: a client has no A-Life: the beacon journey of a group is built on the host (a later step). Until then a clear message instead of a script error.
    if alife() == nil then
        if db.actor and news_manager and news_manager.send_tip then
            news_manager.send_tip(db.actor, "Co-op: the beacon journey is not ready yet.", nil, nil, nil, nil)
        end
        return false
    end
    if state.trip or not db.actor or not db.actor:alive() or impl.overloaded() then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (beacon journey on a client): hunk 1/1 (begin: guard)' '-- COOP: a client has no A-Life: the beacon journey of a group is built on the host (a later' $o $n

# Edit 20: SHARED RADIO BEACONS, step 2 (the same active lz_nm_beacons.script; it applies after edit 18): a client PLACES a beacon (the host creates it at the position of the client, the
# item of the client is taken when the name is confirmed), a client DESTROYS a beacon by the hold of the use key (the hold runs on the client) and by shooting (the hits are counted on the host,
# everybody gets the message). ADDITIVE: one block after the block of edit 18, the functions are wrapped. The handlers are registered by patch_beaconnet2.ps1 (coop_net.script).
$o = @'
			impl.coop_beacon_log("[coop-beacons] client marks failed: " .. tostring(err))
		end
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			impl.coop_beacon_log("[coop-beacons] client marks failed: " .. tostring(err))
		end
	end
end

-- COOP: shared radio beacons, step 2 (a client PLACES a beacon, a client DESTROYS a beacon by the hold of the use key or by shooting). Additive, like step 1: the functions of
-- the mod and of step 1 are wrapped, nothing of the text above is changed; the state lives in impl.
-- PLACING: the item of the client is a game object on its machine and a server object on the host. The client sends "bcnput" (item id + its look direction); the HOST creates
-- the beacon at the position of the client (the host knows it), writes it to the list of the host hero (the shared list), tells the client to open the name dialog (bcnname).
-- The item of the client is taken only when the client confirms the name (bcnok), or after 60 s; a cancel (bcncancel) removes the beacon and the item stays (the host never has
-- to create an item inside the inventory of a client). A text for ONE player goes to all clients with the actor id in front (bcnto); every client reads only its own.
-- DESTROYING: the hold of the use key runs on the client (the tip with the percents is local), the confirmed destroy goes to the host (step 1: bcndel). The hits of the binder
-- are counted on the host only (a client ignores its own hit callback: it has no A-Life); the host tells everybody when a beacon is destroyed by shooting.
function impl.coop_placed_map()
	local map = impl.coop_placed
	if not map then
		map = {}
		impl.coop_placed = map
		impl.coop_place_at = {}
	end
	return map
end

-- HOST: a text of the game for ONE player (payload: the actor id of the player, the id of a string of the game)
function impl.coop_tell_player(actor_id, text_id)
	pcall(function() coop_net.send("bcnto", tostring(actor_id) .. "\29" .. tostring(text_id)) end)
end

function impl.coop_valid_vertex(v)
	v = tonumber(v)
	return v ~= nil and v >= 0 and v < 4294967295
end

-- HOST: the level vertex and the game vertex for an object put next to the actor object of a client (the host never trusts one source: the A-Life object of the
-- client, then the host hero as the last resort; the game vertex of another level is never used)
function impl.coop_vertices(actor_obj, position)
	local lv, gv = nil, nil
	pcall(function()
		if level.vertex_id then
			local v = level.vertex_id(position)
			if impl.coop_valid_vertex(v) then lv = v end
		end
	end)
	local server = alife():object(actor_obj:id(), true)
	if server then
		if not lv and impl.coop_valid_vertex(server.m_level_vertex_id) then lv = server.m_level_vertex_id end
		if impl.coop_valid_vertex(server.m_game_vertex_id) then gv = server.m_game_vertex_id end
	end
	if not lv then lv = db.actor:level_vertex_id() end
	if not gv then gv = db.actor:game_vertex_id() end
	pcall(function()
		local mine = game_graph():vertex(gv):level_id()
		local host_level = game_graph():vertex(db.actor:game_vertex_id()):level_id()
		if mine ~= host_level then gv = db.actor:game_vertex_id() end
	end)
	return lv, gv
end

-- HOST: a client uses the "place a radio point" item (payload: item id, the look direction x and z of the client)
function coop_on_place(actor_id, payload)
	if alife() == nil or not db.actor then return end
	actor_id = tonumber(actor_id)
	local item_s, dx_s, dz_s = string.match(payload or "", "^(%d+)\29(%-?[%d%.]+)\29(%-?[%d%.]+)$")
	local item_id = tonumber(item_s)
	local actor_obj = actor_id and level.object_by_id(actor_id) or nil
	if not item_id or not actor_obj or not actor_obj:alive() then return end
	local placed = impl.coop_placed_map()
	local now = time_global()
	local last = impl.coop_place_at[actor_id]
	if last and now - last < 2500 then return end
	impl.coop_place_at[actor_id] = now
	for _, rec in pairs(placed) do
		if rec.item_id == item_id then return end -- this item is already placed, the name dialog is open
	end
	local item = alife():object(item_id, true)
	if not item or tonumber(item.parent_id) ~= actor_id or item:section_name() ~= "lz_nm_radio_beacon" then
		impl.coop_tell_player(actor_id, "lz_nm_action_requires_inventory")
		return
	end
	local dx, dz = tonumber(dx_s) or 1, tonumber(dz_s) or 0
	local length = math.sqrt(dx * dx + dz * dz)
	if length > 0.001 then dx, dz = dx / length, dz / length else dx, dz = 1, 0 end
	local actor_position = actor_obj:position()
	local position = vector():set(actor_position.x + dx * 1.5, actor_position.y, actor_position.z + dz * 1.5)
	-- the same ground probe as in the solo placement, the client actor is ignored
	local ground_ray = ray_pick()
	ground_ray:set_flags(3)
	ground_ray:set_range(6)
	ground_ray:set_ignore_object(actor_obj)
	ground_ray:set_position(vector():set(position.x, actor_position.y + 2, position.z))
	ground_ray:set_direction(vector():set(0, -1, 0))
	if ground_ray:query() then
		position.y = actor_position.y + 2 - ground_ray:get_distance() - 0.02
	else
		position.y = actor_position.y - 0.02
	end
	local lv, gv = impl.coop_vertices(actor_obj, position)
	local object = alife():create("lz_nm_radio_beacon_world", position, lv, gv)
	if not object then
		impl.coop_tell_player(actor_id, "lz_nm_beacon_place_failed")
		return
	end
	object.angle = vector():set(0, math.atan2(dx, dz), 0)
	local ids = impl.load_beacon_ids()
	table.insert(ids, object.id)
	impl.save_beacon_ids(ids)
	xr_logic.pstor_store(db.actor, BEACON_NAME_PREFIX .. tostring(object.id), impl.generated_beacon_name())
	placed[object.id] = { actor = actor_id, item_id = item_id, at = now }
	impl.refresh_beacon_marker(true)
	impl.coop_host_resend()
	impl.coop_beacon_log(string.format("[coop-beacons] client place: actor=%s item=%s beacon=%s lv=%s gv=%s", tostring(actor_id), tostring(item_id), tostring(object.id), tostring(lv), tostring(gv)))
	pcall(function() coop_net.send("bcnname", tostring(actor_id) .. "\29" .. tostring(object.id)) end)
end

-- HOST: the placing of a client is final: the item of the client is taken (once)
function impl.coop_finish_place(id)
	local placed = impl.coop_placed_map()
	local rec = placed[id]
	if not rec then return false end
	placed[id] = nil
	local item = alife():object(rec.item_id, true)
	if item and tonumber(item.parent_id) == rec.actor and item:section_name() == "lz_nm_radio_beacon" then
		alife():release(item, true)
	end
	return true
end

function coop_on_confirm(actor_id, payload)
	if alife() == nil or not db.actor then return end
	local id = tonumber(payload)
	local rec = id and impl.coop_placed_map()[id] or nil
	if not rec or rec.actor ~= tonumber(actor_id) then return end
	impl.coop_finish_place(id)
end

-- HOST: the client cancelled the name dialog: the beacon goes away, the item of the client was never taken
function coop_on_cancel(actor_id, payload)
	if alife() == nil or not db.actor then return end
	actor_id = tonumber(actor_id)
	local id = tonumber(payload)
	local placed = impl.coop_placed_map()
	local rec = id and placed[id] or nil
	if not rec or rec.actor ~= actor_id then return end
	placed[id] = nil
	local object = alife():object(id, true)
	impl.clear_beacon(id)
	if object and object:section_name() == "lz_nm_radio_beacon_world" then alife():release(object, true) end
	impl.refresh_beacon_marker(true)
	impl.coop_tell_player(actor_id, "lz_nm_beacon_place_cancelled")
	impl.coop_host_resend()
end

-- HOST: a placing nobody confirmed for 60 s (the client left, the dialog did not open) is final, as in solo
function impl.coop_place_tick(now)
	for id, rec in pairs(impl.coop_placed_map()) do
		if now - rec.at > 60000 then impl.coop_finish_place(id) end
	end
end

impl.coop_step1_update_marker = update_marker
function update_marker(now)
	impl.coop_step1_update_marker(now)
	if alife() ~= nil and impl.coop_placed and next(impl.coop_placed) ~= nil then pcall(impl.coop_place_tick, now) end
end

-- HOST: a beacon destroyed by hits (shooting, knife, explosion) is destroyed for everybody: the same message to all, the new list to all
impl.coop_base_handle_hit = handle_binder_hit
function handle_binder_hit(binder, object, amount, who)
	if alife() == nil then return end -- CLIENT: the hits are counted on the host (a client has no A-Life)
	local id = object and object:id() or nil
	local had = id ~= nil and impl.has_beacon_id(id)
	impl.coop_base_handle_hit(binder, object, amount, who)
	if had and not impl.has_beacon_id(id) then
		local knife_hits = math.floor((binder.hits or 0) / 16)
		pcall(function()
			coop_net.send("bcnmsg", knife_hits >= 2 and "lz_nm_beacon_deactivated" or "lz_nm_beacon_destroyed")
		end)
		impl.coop_placed_map()[id] = nil
		impl.coop_host_resend()
	end
end

-- CLIENT: a text for this player only
function coop_on_message_to(payload)
	if alife() ~= nil or not db.actor then return end
	local who, text = string.match(payload or "", "^(%d+)\29(.+)$")
	if who and text and tonumber(who) == db.actor:id() then core.message(text) end
end

-- CLIENT: the host created the beacon of this player: the name dialog opens when the list with this beacon came (or after 4 s)
function coop_on_name_request(payload)
	if alife() ~= nil or not db.actor then return end
	local who, id = string.match(payload or "", "^(%d+)\29(%d+)$")
	if who and tonumber(who) == db.actor:id() then
		local cli = impl.coop_cli()
		cli.name_id = tonumber(id)
		cli.name_since = time_global()
	end
end

-- CLIENT: the use of the item: the host places the beacon (step 1 had a message here)
impl.coop_step1_place_beacon = place_beacon
function place_beacon(item)
	if alife() ~= nil then return impl.coop_step1_place_beacon(item) end
	if not item or not db.actor then return false end
	local cli = impl.coop_cli()
	local now = time_global()
	if cli.put_at and now - cli.put_at < 2500 then return false end
	cli.put_at = now
	local direction = db.actor:direction()
	pcall(function()
		coop_net.send_host("bcnput", tostring(item:id()) .. "\29" .. string.format("%.4f\29%.4f", direction.x, direction.z))
	end)
	return false
end

-- CLIENT: the name dialog of a placed beacon: Save = the name goes to the host (step 1) and the placing is confirmed, Cancel = the host removes the beacon
impl.coop_base_confirm_install = confirm_beacon_install
function confirm_beacon_install(id)
	if alife() ~= nil then return impl.coop_base_confirm_install(id) end
	id = tonumber(id)
	if not id then return false end
	pcall(function() coop_net.send_host("bcnok", tostring(id)) end)
	core.message("lz_nm_beacon_placed")
	return true
end

impl.coop_base_cancel_install = cancel_beacon_install
function cancel_beacon_install(id)
	if alife() ~= nil then return impl.coop_base_cancel_install(id) end
	id = tonumber(id)
	if not id then return false end
	pcall(function() coop_net.send_host("bcncancel", tostring(id)) end)
	return true
end

-- CLIENT: what the facade does every frame on the host (the hold of the use key, the dialogs); the facade does not run its update chain on a client
function impl.coop_client_dispatch_ui()
	local requests = take_ui_requests()
	if not requests then return end
	local pda = lz_new_mechanics_pda
	if requests.refresh and pda and pda.refresh_beacon_ui then pda.refresh_beacon_ui() end
	if requests.destroy_confirmation_id and pda and pda.show_beacon_destroy_confirmation then
		pda.show_beacon_destroy_confirmation(requests.destroy_confirmation_id)
	end
	if requests.name_dialog_id then
		local opened = false
		if pda and pda.show_beacon_name_dialog then
			get_hud():HideActorMenu()
			opened = pda.show_beacon_name_dialog(requests.name_dialog_id, true)
		end
		if not opened then confirm_beacon_install(requests.name_dialog_id) end
	end
end

function impl.coop_client_frame(now)
	impl.update_beacon_hold(now)
	local cli = impl.coop_cli()
	if cli.name_id then
		local ready = false
		for _, b in ipairs(cli.list) do
			if b.id == cli.name_id then ready = true end
		end
		if ready or now - (cli.name_since or now) > 4000 then
			state.ui_name_dialog_id = cli.name_id
			cli.name_id = nil
		end
	end
	impl.coop_client_dispatch_ui()
end

impl.coop_step1_client_update = coop_client_update
function coop_client_update()
	impl.coop_step1_client_update()
	if alife() ~= nil or not db.actor then return end
	local ok, err = pcall(impl.coop_client_frame, time_global())
	if not ok and not impl.coop_frame_err then
		impl.coop_frame_err = true
		impl.coop_beacon_log("[coop-beacons] client frame failed: " .. tostring(err))
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 2): hunk 1/1 (end block: placing by a client, hold-use and shooting)' '-- COOP: shared radio beacons, step 2 (a client PLACES a beacon, a client DESTROYS a beacon' $o $n

# Edit 21: SHARED RADIO BEACONS, step 2b (the same active lz_nm_beacons.script; it applies after edit 20): the text "the radio point is placed" of a client comes from the host.
# ADDITIVE: one block after the block of edit 20, the functions are wrapped.
$o = @'
		impl.coop_beacon_log("[coop-beacons] client frame failed: " .. tostring(err))
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		impl.coop_beacon_log("[coop-beacons] client frame failed: " .. tostring(err))
	end
end

-- COOP: shared radio beacons, step 2b. The text "the radio point is placed" for a client comes from the HOST (bcnto, the path that already works for the other texts); the client does not make
-- it itself (it was not shown there). Additive: wrappers of the functions of step 2.
impl.coop_step2_on_confirm = coop_on_confirm
function coop_on_confirm(actor_id, payload)
	local id = tonumber(payload)
	local rec = id and impl.coop_placed_map()[id] or nil
	local mine = rec ~= nil and rec.actor == tonumber(actor_id)
	impl.coop_step2_on_confirm(actor_id, payload)
	if mine and alife() ~= nil then impl.coop_tell_player(actor_id, "lz_nm_beacon_placed") end
end

impl.coop_step2_confirm_install = confirm_beacon_install
function confirm_beacon_install(id)
	if alife() ~= nil then return impl.coop_step2_confirm_install(id) end
	id = tonumber(id)
	if not id then return false end
	pcall(function() coop_net.send_host("bcnok", tostring(id)) end)
	return true
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 2b): hunk 1/1 (end block: the text "placed" from the host)' $n $o $n

# Edit 22: SHARED RADIO BEACONS, step 3 (the same active lz_nm_beacons.script; it applies after edit 21): the GROUP beacon journey in a coop session (the legacy mode; the host decides, every machine checks itself, every player moves itself). ADDITIVE: one block after the block of edit 21.
$o = @'
impl.coop_step2_confirm_install = confirm_beacon_install
function confirm_beacon_install(id)
	if alife() ~= nil then return impl.coop_step2_confirm_install(id) end
	id = tonumber(id)
	if not id then return false end
	pcall(function() coop_net.send_host("bcnok", tostring(id)) end)
	return true
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
impl.coop_step2_confirm_install = confirm_beacon_install
function confirm_beacon_install(id)
	if alife() ~= nil then return impl.coop_step2_confirm_install(id) end
	id = tonumber(id)
	if not id then return false end
	pcall(function() coop_net.send_host("bcnok", tostring(id)) end)
	return true
end

-- COOP: shared radio beacons, step 3 (the GROUP beacon journey, the legacy mode: fade, 2 s, teleport, game time, wear). The journey window of ~pf-travel needs the pause of the game, which a coop
-- session does not have (CGamePersistent::CanBePaused), so in coop every journey is this one. Additive: nothing of the text above is changed; the state lives in impl.
-- ANY player may start it (the host or a client: bcntrip). The HOST decides: the beacon exists, the shared cooldown (the hero pstor of the host, as in solo) is over, ALL living players stand
-- within a radius of the player who starts it. Then every machine checks ITSELF (bleeding, radiation, overload, vehicle: bcntp -> bcnrdy), and when everybody is ready the host finds one safe landing
-- per player around the beacon and sends them (bcntg). Every player fades, 2 s later teleports itself (a client moves its own actor: there is no engine way to move a remote player), wears its own
-- equipment and gets the message "travel complete" (which starts the cooldown message, ~pf-travel hooks it). The host changes the game time and the weather once. Not yet: a journey by vehicle,
-- the events of the road. The texts "Co-op: ..." are English for now.
impl.COOP_GROUP_RADIUS = 5
impl.COOP_PREPARE_MS = 4000

-- a session of coop = the registry of the players exists (coop_actor.script is loaded by the binder of the mp actor)
function coop_active()
	local module = rawget(_G, "coop_actor")
	if not module or not module.players then return false end
	local ok, players = pcall(module.players)
	return ok and type(players) == "table" and next(players) ~= nil
end

-- HOST: a text of the game (or an English text) for everybody / for one player
function impl.coop_say_all(text)
	core.message(text)
	pcall(function() coop_net.send("bcnmsg", text) end)
end

function impl.coop_say(actor_id, text)
	if db.actor and tonumber(actor_id) == db.actor:id() then
		core.message(text)
	else
		impl.coop_tell_player(actor_id, text)
	end
end

-- the cooldown note, the same news as ~pf-travel makes (the text is made on the machine that shows it: its own language)
function impl.coop_cooldown_note(text)
	pcall(function()
		xr_sound.set_sound_play(db.actor:id(), "pda_tips")
		db.actor:give_game_news(game.translate_string("st_tip"), text, "pf_actor_thought_icon", 0, 7000, 0)
	end)
end

-- CLIENT: a formatted text (payload: the id of a string with one %d, the number)
function coop_on_message_n(payload)
	if alife() ~= nil or not db.actor then return end
	local id, n = string.match(payload or "", "^([^\29]+)\29(%d+)$")
	if id then impl.coop_cooldown_note(string.format(game.translate_string(id), tonumber(n))) end
end

-- HOST: the shared cooldown; true = the journey is not allowed now (everybody gets the note)
function impl.coop_say_cooldown()
	local module = rawget(_G, "pf_travel_cooldown")
	if not module or not module.remaining then return false end
	local value, kind = module.remaining()
	if not value or value <= 0 then return false end
	local id = kind == "encounter" and "pf_travel_cooldown_dialog" or "pf_travel_cooldown_blocked"
	local minutes = math.ceil(value / 60)
	impl.coop_cooldown_note(string.format(game.translate_string(id), minutes))
	pcall(function() coop_net.send("bcnmsgn", id .. "\29" .. tostring(minutes)) end)
	return true
end

-- every living player the host knows (id, game object), ordered by id; the host hero is always in the list
function impl.coop_players_alive()
	local list, seen = {}, {}
	local module = rawget(_G, "coop_actor")
	local ok, map = pcall(function() return module.players() end)
	if ok and type(map) == "table" then
		for id, obj in pairs(map) do
			local alive = false
			pcall(function() alive = obj:alive() end)
			if alive then
				table.insert(list, { id = tonumber(id), obj = obj })
				seen[tonumber(id)] = true
			end
		end
	end
	if db.actor and db.actor:alive() and not seen[db.actor:id()] then
		table.insert(list, { id = db.actor:id(), obj = db.actor })
	end
	table.sort(list, function(a, b) return a.id < b.id end)
	return list
end

-- EVERY machine: may this player go now? (the same conditions as in solo; a vehicle is not supported yet)
function impl.coop_travel_check()
	local actor = db.actor
	if not actor or not actor:alive() then return false, "Co-op: you cannot travel now." end
	if actor.IsInCar and actor:IsInCar() then
		return false, "Co-op: leave the vehicle first (a journey by vehicle is not ready yet)."
	end
	if actor.bleeding > 0 then return false, "lz_nm_beacon_bleeding" end
	if actor.radiation > 0.10 then return false, "lz_nm_beacon_radiation" end
	local ok, weight, maximum = pcall(function() return pf_travel_route.capacity(actor) end)
	if ok and weight and maximum and weight >= maximum then return false, "pf_travel_overloaded" end
	return true, ""
end

function impl.coop_fade()
	pcall(function() get_hud():HidePdaMenu() end)
	pcall(function()
		if ixray_fadefx and ixray_fadefx.travel_effect then
			ixray_fadefx.travel_effect()
		else
			level.add_complex_effector("fade_in_out", 105183)
		end
	end)
end

-- the entry of ~pf-travel (begin): the host starts at once, a client asks the host
function coop_travel_request(id)
	id = tonumber(id)
	if not id or not db.actor then return false end
	if alife() == nil then
		pcall(function() coop_net.send_host("bcntrip", tostring(id)) end)
		return true
	end
	return impl.coop_travel_start(db.actor:id(), id)
end

function coop_on_travel_request(actor_id, payload)
	if alife() == nil or not db.actor then return end
	impl.coop_travel_start(tonumber(actor_id), tonumber(payload))
end

-- HOST: the checks that need no answer of the others, then the question to everybody
function impl.coop_travel_start(init_id, beacon_id)
	local now = time_global()
	local running = impl.coop_trip
	if running then
		if now - running.at < 15000 then
			impl.coop_say(init_id, "Co-op: a journey is already being prepared.")
			return false
		end
		impl.coop_trip = nil
	end
	local object = beacon_id and alife():object(beacon_id, true) or nil
	if not object or object:section_name() ~= "lz_nm_radio_beacon_world" or not impl.has_beacon_id(beacon_id) then
		impl.coop_say(init_id, "lz_nm_beacon_destroyed")
		return false
	end
	if impl.coop_say_cooldown() then return false end
	local players = impl.coop_players_alive()
	local init
	for _, p in ipairs(players) do
		if p.id == init_id then init = p end
	end
	if not init then return false end
	local ip = init.obj:position()
	for _, p in ipairs(players) do
		local pp = p.obj:position()
		local dx, dy, dz = pp.x - ip.x, pp.y - ip.y, pp.z - ip.z
		if math.sqrt(dx * dx + dy * dy + dz * dz) > impl.COOP_GROUP_RADIUS then
			impl.coop_say_all(string.format("Co-op: the whole group must stand within %d m of the player who starts the journey (too far: %s).", impl.COOP_GROUP_RADIUS, tostring(p.obj:name())))
			return false
		end
	end
	local bp = object.position
	local dx, dy, dz = bp.x - ip.x, bp.y - ip.y, bp.z - ip.z
	local distance = math.sqrt(dx * dx + dy * dy + dz * dz)
	if distance < 1 then
		impl.coop_say(init_id, "lz_nm_beacon_too_close")
		return false
	end
	impl.coop_trip_no = (impl.coop_trip_no or 0) + 1
	local trip = { no = impl.coop_trip_no, beacon = beacon_id, init = init_id, group = {}, replies = {}, at = now,
		deadline = now + impl.COOP_PREPARE_MS, phase = "prepare", distance = distance }
	local ids = {}
	for _, p in ipairs(players) do
		trip.group[p.id] = p
		table.insert(ids, tostring(p.id))
	end
	impl.coop_trip = trip
	pcall(function() coop_net.send("bcntp", string.format("%d\29%d\29%s", trip.no, beacon_id, table.concat(ids, ","))) end)
	if trip.group[db.actor:id()] then
		local ok, reason = impl.coop_travel_check()
		trip.replies[db.actor:id()] = { ok = ok, reason = reason }
	end
	return true
end

-- CLIENT: the host asks everybody in the group whether it can go
function coop_on_trip_prepare(payload)
	if alife() ~= nil or not db.actor then return end
	local no_s, beacon_s, ids = string.match(payload or "", "^(%d+)\29(%d+)\29([%d,]*)$")
	if not no_s then return end
	local mine = false
	for token in string.gmatch(ids, "%d+") do
		if tonumber(token) == db.actor:id() then mine = true end
	end
	if not mine then return end
	local ok, reason = impl.coop_travel_check()
	pcall(function() coop_net.send_host("bcnrdy", no_s .. "\29" .. (ok and "1" or "0") .. "\29" .. tostring(reason or "")) end)
end

-- HOST: the answer of a client
function coop_on_trip_ready(actor_id, payload)
	if alife() == nil or not db.actor then return end
	local no_s, ok_s, reason = string.match(payload or "", "^(%d+)\29([01])\29(.*)$")
	local trip = impl.coop_trip
	actor_id = tonumber(actor_id)
	if not trip or trip.phase ~= "prepare" or tonumber(no_s) ~= trip.no or not trip.group[actor_id] then return end
	trip.replies[actor_id] = { ok = ok_s == "1", reason = reason }
end

-- HOST: the landings: one safe place per player around the beacon, at least 1.2 m from each other (the search of the solo journey, but it does not stop at the first one)
function impl.coop_find_landings(object, count)
	local probe = ray_pick()
	probe:set_flags(rq_target.rqtStatic)
	local beacon_position = object.position
	local result = {}
	local function take(point)
		for _, q in ipairs(result) do
			local dx, dz = q.x - point.x, q.z - point.z
			if dx * dx + dz * dz < 1.44 and math.abs(q.y - point.y) < 1.5 then return end
		end
		table.insert(result, point)
	end
	local anchor
	local id = object.m_level_vertex_id
	if id and level.valid_vertex_id(id) and level.is_accessible_vertex_id(id) then
		local point = level.vertex_position(id)
		local dx, dz = point.x - beacon_position.x, point.z - beacon_position.z
		local distance_sqr = dx * dx + dz * dz
		if distance_sqr >= BEACON_LANDING.min_radius_sqr and distance_sqr <= BEACON_LANDING.max_radius_sqr and
			math.abs(point.y - beacon_position.y) <= BEACON_LANDING.max_height_difference then
			anchor = point
			local destination = impl.beacon_landing_candidate(probe, point, beacon_position, object.id, anchor)
			if destination then take(destination) end
		end
	end
	for _, radius in ipairs(BEACON_LANDING.radii) do
		for _, direction in ipairs(BEACON_LANDING.directions) do
			if #result >= count then return result end
			local point = vector():set(beacon_position.x + direction[1] * radius, beacon_position.y, beacon_position.z + direction[2] * radius)
			local destination = impl.beacon_landing_candidate(probe, point, beacon_position, object.id, anchor)
			if destination then take(destination) end
		end
	end
	return result
end

-- HOST: everybody answered "ready": the journey goes
function impl.coop_trip_launch(trip, now)
	local object = alife():object(trip.beacon, true)
	if not object then
		impl.coop_say_all("lz_nm_beacon_destroyed")
		impl.coop_trip = nil
		return
	end
	local count = 0
	for _ in pairs(trip.group) do count = count + 1 end
	local ok, landings = pcall(impl.coop_find_landings, object, count)
	if not ok or not landings or #landings < count then
		impl.coop_beacon_log(string.format("[coop-beacons] journey: no landings for %d players (%s)", count, tostring(ok and (landings and #landings) or landings)))
		impl.coop_say_all("lz_nm_beacon_no_safe_landing")
		impl.coop_trip = nil
		return
	end
	local order = { trip.init }
	local others = {}
	for id in pairs(trip.group) do
		if id ~= trip.init then table.insert(others, id) end
	end
	table.sort(others)
	for _, id in ipairs(others) do table.insert(order, id) end
	local hours, damage = impl.travel_cost(trip.distance)
	trip.whole_hours = math.floor(hours)
	trip.minutes = math.floor((hours - trip.whole_hours) * 60 + 0.5)
	trip.damage = damage
	trip.dest = {}
	local records = {}
	for i, id in ipairs(order) do
		local p = landings[i]
		trip.dest[id] = p
		table.insert(records, string.format("%d,%.3f,%.3f,%.3f", id, p.x, p.y, p.z))
	end
	trip.phase = "go"
	trip.due = now + BEACON_TRAVEL_DELAY_MS
	impl.coop_beacon_log(string.format("[coop-beacons] journey %d: %d player(s) to beacon %s, %.0f m, %dh%dm", trip.no, count, tostring(trip.beacon), trip.distance, trip.whole_hours, trip.minutes))
	pcall(function() coop_net.send("bcntg", string.format("%d\29%.5f\29%s", trip.no, damage, table.concat(records, "\30"))) end)
	if trip.group[db.actor:id()] then impl.coop_fade() end
end

-- HOST: the time of the journey is over: the host moves itself and changes the time and the weather once
function impl.coop_trip_finish(trip)
	impl.coop_trip = nil
	local mine = trip.dest[db.actor:id()]
	if mine then pcall(impl.damage_travel_equipment, trip.damage) end
	level.change_game_time(0, trip.whole_hours, trip.minutes)
	if surge_manager and surge_manager.get_surge_manager then
		surge_manager.get_surge_manager().time_forwarded = true
	end
	if psi_storm_manager and psi_storm_manager.get_psi_storm_manager then
		psi_storm_manager.get_psi_storm_manager().time_forwarded = true
	end
	if level_weathers and level_weathers.get_weather_manager then
		level_weathers.get_weather_manager():forced_weather_change()
	end
	if mine then
		db.actor:set_actor_position(mine)
		core.message("lz_nm_beacon_travel_complete")
		core.refresh_actor_menu()
	else
		-- the host hero holds the shared cooldown: it starts even when the host itself did not travel (dead, away)
		local cooldown = rawget(_G, "pf_travel_cooldown")
		if cooldown and cooldown.start then pcall(cooldown.start) end
	end
end

-- HOST: every frame (with the marker work): the answers, the cancel, the end of the journey
function impl.coop_trip_tick(now)
	local trip = impl.coop_trip
	if not trip then return end
	if trip.phase == "prepare" then
		local missing, failed
		for id, p in pairs(trip.group) do
			local r = trip.replies[id]
			if not r then
				missing = missing or p
			elseif not r.ok then
				failed = failed or { id = id, reason = r.reason }
			end
		end
		if failed then
			impl.coop_say(failed.id, failed.reason)
			impl.coop_say_all("Co-op: the journey was cancelled: a player cannot go now.")
			impl.coop_trip = nil
		elseif missing then
			if now >= trip.deadline then
				impl.coop_say_all("Co-op: the journey was cancelled: no answer from " .. tostring(missing.obj:name()) .. ".")
				impl.coop_trip = nil
			end
		else
			impl.coop_trip_launch(trip, now)
		end
	elseif trip.phase == "go" and now >= trip.due then
		impl.coop_trip_finish(trip)
	end
end

impl.coop_step3_update_marker = update_marker
function update_marker(now)
	impl.coop_step3_update_marker(now)
	if alife() ~= nil and impl.coop_trip then
		local ok, err = pcall(impl.coop_trip_tick, now)
		if not ok then
			impl.coop_trip = nil
			impl.coop_beacon_log("[coop-beacons] journey tick failed: " .. tostring(err))
		end
	end
end

-- CLIENT: the host sent the landings: this player fades and is moved 2 s later
function coop_on_trip_go(payload)
	if alife() ~= nil or not db.actor then return end
	local no_s, damage_s, records = string.match(payload or "", "^(%d+)\29([%d%.]+)\29(.*)$")
	if not no_s then return end
	for rec in string.gmatch(records .. "\30", "([^\30]*)\30") do
		local id, x, y, z = string.match(rec, "^(%d+),(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+)$")
		if id and tonumber(id) == db.actor:id() then
			impl.coop_cli().go = { due = time_global() + BEACON_TRAVEL_DELAY_MS, x = tonumber(x), y = tonumber(y), z = tonumber(z), damage = tonumber(damage_s) }
			impl.coop_fade()
			return
		end
	end
end

-- CLIENT: the moment of the move
function impl.coop_client_travel_frame(now)
	local cli = impl.coop_cli()
	local go = cli.go
	if not go or now < go.due then return end
	cli.go = nil
	pcall(impl.damage_travel_equipment, go.damage)
	db.actor:set_actor_position(vector():set(go.x, go.y, go.z))
	core.message("lz_nm_beacon_travel_complete")
	pcall(core.refresh_actor_menu)
end

impl.coop_step3_client_update = coop_client_update
function coop_client_update()
	impl.coop_step3_client_update()
	if alife() ~= nil or not db.actor then return end
	local ok, err = pcall(impl.coop_client_travel_frame, time_global())
	if not ok and not impl.coop_travel_err then
		impl.coop_travel_err = true
		impl.coop_beacon_log("[coop-beacons] client journey failed: " .. tostring(err))
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 3): hunk 1/1 (end block: the group journey)' '-- COOP: shared radio beacons, step 3 (the GROUP beacon journey, the legacy mode: fade, 2 s,' $o $n

# Edit 23: ~pf-travel/pf_travel.script: in a coop session the journey is the group journey of lz_nm_beacons (the window of the journey needs the pause of the game). ADDITIVE: at the end of the file, after the block of edit 19 nothing is moved.
$o = @'
    state.registered=true
end
on_game_start()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    state.registered=true
end
on_game_start()

-- COOP: the beacon journey in a coop session. The journey window needs the pause of the game, which a coop session does not have (CGamePersistent::CanBePaused is false), so every journey
-- there is the GROUP journey of lz_nm_beacons (coop_travel_request: the host decides, a client asks the host). Outside coop nothing changes: the begin above runs.
state.coop_solo_begin=begin
function begin(id)
    if lz_nm_beacons and lz_nm_beacons.coop_active and lz_nm_beacons.coop_active() then
        return lz_nm_beacons.coop_travel_request(id)
    end
    return state.coop_solo_begin(id)
end
lz_nm_beacons.travel_to_beacon=begin
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (group journey in coop): hunk 1/1 (end of the file)' $n $o $n

# Edit 24: SHARED RADIO BEACONS, step 3b (the same active lz_nm_beacons.script; it applies after edit 22): the cooldown of a client counted by its own steady clock from the seconds of the host (bcncd), the list of the beacons found again after the death of the host. ADDITIVE: one block after the block of edit 22.
$o = @'
impl.coop_step3_client_update = coop_client_update
function coop_client_update()
	impl.coop_step3_client_update()
	if alife() ~= nil or not db.actor then return end
	local ok, err = pcall(impl.coop_client_travel_frame, time_global())
	if not ok and not impl.coop_travel_err then
		impl.coop_travel_err = true
		impl.coop_beacon_log("[coop-beacons] client journey failed: " .. tostring(err))
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
impl.coop_step3_client_update = coop_client_update
function coop_client_update()
	impl.coop_step3_client_update()
	if alife() ~= nil or not db.actor then return end
	local ok, err = pcall(impl.coop_client_travel_frame, time_global())
	if not ok and not impl.coop_travel_err then
		impl.coop_travel_err = true
		impl.coop_beacon_log("[coop-beacons] client journey failed: " .. tostring(err))
	end
end

-- COOP: shared radio beacons, step 3b (fixes after the first test of the group journey). Additive: nothing of the text above is changed; the state lives in impl.
-- (1) THE COOLDOWN OF A CLIENT. ~pf-travel counts it in the GAME time of the machine (game.get_game_time) and keeps it in the hero storage of the machine. On a client that clock
-- did not run (the cooldown stood still at 30 min), and the HOST is the one that decides whether a journey may start anyway. So the host sends the seconds left (bcncd, after the
-- journey) and the client counts them by its own steady clock (time_global); pf_travel_cooldown.remaining on a client answers from that, and ignores the stale local value
-- (the "encounter" breath of the solo code stays as it was). A late joiner sees no cooldown in the tab; the host still refuses the journey.
function coop_on_cooldown(payload)
	if alife() ~= nil or not db.actor then return end
	local seconds, kind = string.match(payload or "", "^([%d%.]+)\29([%a_]*)$")
	seconds = tonumber(seconds)
	if not seconds then return end
	if seconds <= 0 then
		impl.coop_cd = nil
	else
		impl.coop_cd = { at = time_global() + seconds * 1000, kind = (kind ~= nil and kind ~= "") and kind or "travel" }
	end
end

function impl.coop_cd_clock_install()
	if impl.coop_cd_installed then return end
	local module = rawget(_G, "pf_travel_cooldown")
	if not module or not module.remaining then return end
	impl.coop_cd_installed = true
	local base_remaining = module.remaining
	module.remaining = function(...)
		if alife() == nil and db.actor then
			local cd = impl.coop_cd
			if cd then
				local left = (cd.at - time_global()) / 1000
				if left > 0 then return left, cd.kind end
				impl.coop_cd = nil
			end
			local value, kind = base_remaining(...)
			if kind == "encounter" and value and value > 0 then return value, kind end
			return 0
		end
		return base_remaining(...)
	end
end

-- HOST: after the journey the host tells the clients how long the cooldown is (it was started by the message "travel complete", see ~pf-travel)
impl.coop_step4_trip_finish = impl.coop_trip_finish
function impl.coop_trip_finish(trip)
	impl.coop_step4_trip_finish(trip)
	pcall(function()
		local module = rawget(_G, "pf_travel_cooldown")
		if not module or not module.remaining then return end
		local value, kind = module.remaining()
		if value and value > 0 then
			coop_net.send("bcncd", string.format("%.1f\29%s", value, tostring(kind or "travel")))
		end
	end)
end

impl.coop_step4_client_update = coop_client_update
function coop_client_update()
	impl.coop_step4_client_update()
	if alife() ~= nil then return end
	local ok, err = pcall(impl.coop_cd_clock_install)
	if not ok and not impl.coop_cd_err then
		impl.coop_cd_err = true
		impl.coop_beacon_log("[coop-beacons] cooldown clock failed: " .. tostring(err))
	end
end

-- (2) THE LIST AFTER THE DEATH OF THE HOST. The list and the names of the beacons are kept in the storage of the HOST hero; a hero that is born again has an empty one, and the list
-- "was discovered" flag stopped the search of the beacons of the world: the beacons stayed in the world, but not in the tab of anybody. Now the host remembers the names, and when
-- the hero is new (or the list is empty while it was not) the list is found again from the beacons of the world and the names are put back.
function impl.coop_persist_tick(now)
	local actor = db.actor
	if not actor or alife() == nil then return end
	local mirror = impl.coop_mirror
	if not mirror then
		mirror = { names = {}, had = 0, next_at = 0 }
		impl.coop_mirror = mirror
	end
	if now < mirror.next_at then return end
	mirror.next_at = now + 1000
	local aid = actor:id()
	local current = impl.load_beacon_ids()
	local renewed = mirror.actor_id ~= nil and mirror.actor_id ~= aid
	if renewed or (#current == 0 and mirror.had > 0) then
		state.beacon_discovery_done = false
		current = impl.ensure_beacon_ids_discovered()
		local restored = 0
		for _, id in ipairs(current) do
			local name = mirror.names[id]
			if name and name ~= "" then
				xr_logic.pstor_store(actor, BEACON_NAME_PREFIX .. tostring(id), name)
				restored = restored + 1
			end
		end
		impl.coop_host_resend()
		impl.coop_beacon_log(string.format("[coop-beacons] hero storage was empty (renewed=%s): %d beacon(s) found in the world, %d name(s) restored", tostring(renewed), #current, restored))
	end
	mirror.actor_id = aid
	mirror.had = #current
	for _, id in ipairs(current) do
		local name = tostring(xr_logic.pstor_retrieve(actor, BEACON_NAME_PREFIX .. tostring(id), "") or "")
		if name ~= "" then mirror.names[id] = name end
	end
end

impl.coop_step4_update_marker = update_marker
function update_marker(now)
	impl.coop_step4_update_marker(now)
	if alife() == nil then return end
	local ok, err = pcall(impl.coop_persist_tick, now)
	if not ok and not impl.coop_persist_err then
		impl.coop_persist_err = true
		impl.coop_beacon_log("[coop-beacons] persist tick failed: " .. tostring(err))
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 3b): hunk 1/1 (end block: cooldown of a client, list after the death of the host)' $n $o $n

# Edit 25: SHARED RADIO BEACONS, step 3c (the same active lz_nm_beacons.script; it applies after edit 24): the wear of the equipment of a CLIENT is sent to the host (bcnwear) and set on the host copy of the items, otherwise the server writes the old condition back. ADDITIVE: one block after the block of edit 24.
$o = @'
impl.coop_step4_update_marker = update_marker
function update_marker(now)
	impl.coop_step4_update_marker(now)
	if alife() == nil then return end
	local ok, err = pcall(impl.coop_persist_tick, now)
	if not ok and not impl.coop_persist_err then
		impl.coop_persist_err = true
		impl.coop_beacon_log("[coop-beacons] persist tick failed: " .. tostring(err))
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
impl.coop_step4_update_marker = update_marker
function update_marker(now)
	impl.coop_step4_update_marker(now)
	if alife() == nil then return end
	local ok, err = pcall(impl.coop_persist_tick, now)
	if not ok and not impl.coop_persist_err then
		impl.coop_persist_err = true
		impl.coop_beacon_log("[coop-beacons] persist tick failed: " .. tostring(err))
	end
end

-- COOP: wear of the equipment of a CLIENT during a beacon journey (edit 25). FACT (diagnostics of 2026-11-28): the client wears its weapons/outfit/helmet locally, but a few seconds later the
-- host copy of the item (the server is the owner of the condition; CCustomOutfit/CWeapon::net_Export send it) writes the old condition back, so the wear is lost. Fix: after the local wear
-- the client sends the new conditions to the host (bcnwear), the host sets them on ITS copy of the items (only lower values, only items of that player, only weapons/outfits/helmets),
-- and the normal export brings the same value back to the client.
function impl.coop_send_wear()
	local list = {}
	db.actor:iterate_inventory(function(_, item)
		if #list < 50 and impl.is_travel_equipment(item) then
			local cond = item:condition()
			if cond and cond > 0 then table.insert(list, string.format("%d=%.4f", item:id(), cond)) end
		end
	end, db.actor)
	if #list > 0 then coop_net.send_host("bcnwear", table.concat(list, ";")) end
end

impl.coop_step5_damage = impl.damage_travel_equipment
function impl.damage_travel_equipment(estimated_damage)
	local result = impl.coop_step5_damage(estimated_damage)
	if alife() == nil and db.actor then
		local ok, err = pcall(impl.coop_send_wear)
		if not ok and not impl.coop_wear_err then
			impl.coop_wear_err = true
			impl.coop_beacon_log("[coop-beacons] sending the wear failed: " .. tostring(err))
		end
	end
	return result
end

-- HOST: the wear of a client (actor_id) arrives as "id=condition;id=condition;..."
function coop_on_wear(actor_id, payload)
	if alife() == nil or not payload or payload == "" then return end
	local applied, seen = 0, 0
	for pair in string.gmatch(payload, "[^;]+") do
		seen = seen + 1
		if seen > 60 then break end
		local id, cond = string.match(pair, "^(%d+)=([%d%.]+)$")
		id, cond = tonumber(id), tonumber(cond)
		if id and cond and cond >= 0.01 and cond <= 1 then
			local object = level.object_by_id(id)
			local parent = object and object:parent()
			if parent and parent:id() == actor_id and impl.is_travel_equipment(object) then
				local current = object:condition()
				if current and cond < current - 0.0005 then
					object:set_condition(cond)
					applied = applied + 1
				end
			end
		end
	end
	if applied > 0 then
		impl.coop_beacon_log(string.format("[coop-beacons] wear of player %s: %d item(s) set on the host", tostring(actor_id), applied))
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 3c: wear of a client to the host): hunk 1/1 (end block)' $n $o $n

# Edit 26: SHARED RADIO BEACONS, step 3d (the same active lz_nm_beacons.script; it applies after edit 25): the cooldown of a CLIENT counted by its GAME clock (the host sends game seconds; edit 24 counted them in real seconds). ADDITIVE: one block after the block of edit 25.
$o = @'
	if applied > 0 then
		impl.coop_beacon_log(string.format("[coop-beacons] wear of player %s: %d item(s) set on the host", tostring(actor_id), applied))
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if applied > 0 then
		impl.coop_beacon_log(string.format("[coop-beacons] wear of player %s: %d item(s) set on the host", tostring(actor_id), applied))
	end
end

-- COOP: the cooldown of a client counted in GAME time (edit 26; replaces coop_on_cooldown of edit 24 - the later definition wins). FACT (test of 2026-11-28): the host sends the seconds
-- left of the cooldown of ~pf-travel, and those are GAME seconds (the world runs about 10 times faster than the real time); edit 24 counted them by the real clock (time_global), so the client
-- still waited 24 minutes when the host was free long ago. Now the client counts them by its game clock (game.get_game_time, which follows the host), so it runs out together with the host.
-- The base of the count is taken 2.5 s after the message (the host changes the game time of the journey just before it sends the cooldown; the packet with the new time may arrive later).
function coop_on_cooldown(payload)
	if alife() ~= nil or not db.actor then return end
	local seconds, kind = string.match(payload or "", "^([%d%.]+)\29([%a_]*)$")
	seconds = tonumber(seconds)
	if not seconds then return end
	impl.coop_cd = nil
	if seconds <= 0 then
		impl.coop_cd2 = nil
	else
		impl.coop_cd2 = { seconds = seconds, recv = time_global(), kind = (kind ~= nil and kind ~= "") and kind or "travel" }
	end
end

function impl.coop_cd2_left()
	local cd = impl.coop_cd2
	if not cd then return nil end
	if not cd.base then
		if time_global() - cd.recv < 2500 then return cd.seconds, cd.kind end
		cd.base = game.get_game_time()
	end
	local left = cd.seconds - game.get_game_time():diffSec(cd.base)
	if left > 0 then return left, cd.kind end
	impl.coop_cd2 = nil
	return nil
end

function impl.coop_cd2_install()
	if impl.coop_cd2_installed or not impl.coop_cd_installed then return end
	local module = rawget(_G, "pf_travel_cooldown")
	if not module or not module.remaining then return end
	impl.coop_cd2_installed = true
	local previous = module.remaining
	module.remaining = function(...)
		if alife() == nil and db.actor then
			local left, kind = impl.coop_cd2_left()
			if left then return left, kind end
		end
		return previous(...)
	end
end

impl.coop_step6_client_update = coop_client_update
function coop_client_update()
	impl.coop_step6_client_update()
	if alife() ~= nil then return end
	local ok, err = pcall(impl.coop_cd2_install)
	if not ok and not impl.coop_cd2_err then
		impl.coop_cd2_err = true
		impl.coop_beacon_log("[coop-beacons] cooldown clock (game time) failed: " .. tostring(err))
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 3d: cooldown of a client in game time): hunk 1/1 (end block)' $n $o $n

# Edit 27: SHARED RADIO BEACONS, step 3e (the same active lz_nm_beacons.script; it applies after edit 26): the cooldown of a CLIENT by the ABSOLUTE game clock of the host (the host sends its clock with the seconds left; no base on the client). ADDITIVE: one block after the block of edit 26.
$o = @'
		impl.coop_beacon_log("[coop-beacons] cooldown clock (game time) failed: " .. tostring(err))
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		impl.coop_beacon_log("[coop-beacons] cooldown clock (game time) failed: " .. tostring(err))
	end
end

-- COOP: the cooldown of a client by the ABSOLUTE game clock (edit 27; replaces coop_on_cooldown and impl.coop_cd2_left of edit 26 - the later definition wins). FACT (test of 2026-11-28): with
-- edit 26 the client ended 9-10 game minutes AFTER the host when the host travelled (2 minutes when the client travelled): the base of the client count (taken on the client a little after the
-- message) was not the moment the host started. Now the host sends its own game clock (seconds since a fixed date; the game clock is shared) with the seconds left, the client works out the
-- moment the cooldown ENDS and compares it with its own clock: no base, no real time. The old message of two fields is still understood (it is sent first, the new one replaces it).
function impl.coop_epoch_seconds()
	local epoch = game.CTime()
	epoch:set(2012, 1, 1, 0, 0, 0, 0)
	return game.get_game_time():diffSec(epoch)
end

impl.coop_step7_trip_finish = impl.coop_trip_finish
function impl.coop_trip_finish(trip)
	impl.coop_step7_trip_finish(trip)
	pcall(function()
		local module = rawget(_G, "pf_travel_cooldown")
		if not module or not module.remaining then return end
		local value, kind = module.remaining()
		if value and value > 0 then
			coop_net.send("bcncd", string.format("%.1f\29%s\29%.1f", value, tostring(kind or "travel"), impl.coop_epoch_seconds()))
		end
	end)
end

function coop_on_cooldown(payload)
	if alife() ~= nil or not db.actor then return end
	local seconds, kind, hostnow = string.match(payload or "", "^([%d%.]+)\29([%a_]*)\29([%d%.]+)$")
	if not seconds then seconds, kind = string.match(payload or "", "^([%d%.]+)\29([%a_]*)$") end
	seconds = tonumber(seconds)
	hostnow = tonumber(hostnow)
	if not seconds then return end
	impl.coop_cd = nil
	if kind == nil or kind == "" then kind = "travel" end
	if seconds <= 0 then
		impl.coop_cd2 = nil
		impl.coop_cd3 = nil
	elseif hostnow then
		impl.coop_cd2 = nil
		impl.coop_cd3 = { finish = hostnow + seconds, kind = kind }
		local ok, mine = pcall(impl.coop_epoch_seconds)
		if ok and mine then
			impl.coop_beacon_log(string.format("[coop-beacons] cooldown from the host: %.0f s left; my game clock minus the host clock: %.1f s", seconds, mine - hostnow))
		end
	else
		impl.coop_cd3 = nil
		impl.coop_cd2 = { seconds = seconds, recv = time_global(), kind = kind }
	end
end

impl.coop_step7_cd2_left = impl.coop_cd2_left
function impl.coop_cd2_left()
	local cd = impl.coop_cd3
	if cd then
		local left = cd.finish - impl.coop_epoch_seconds()
		if left > 0 and left <= 7200 then return left, cd.kind end
		impl.coop_cd3 = nil
		return nil
	end
	return impl.coop_step7_cd2_left()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 3e: cooldown of a client by the absolute game clock): hunk 1/1 (end block)' $n $o $n

# Edit 28: ~pf-travel/pf_travel.script: the beacon journey WINDOW in a coop session runs without the pause of the game (step W1a): the original machine on the HOST, the group protected (level.coop_set_harmless, needs the engine of label harmless1), only the missing game minutes added at the finish. ADDITIVE: one block at the end of the file, after the block of edit 23.
$o = @'
    return state.coop_solo_begin(id)
end
lz_nm_beacons.travel_to_beacon=begin
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    return state.coop_solo_begin(id)
end
lz_nm_beacons.travel_to_beacon=begin

-- COOP: the beacon journey WINDOW in a coop session (step W1a, edit 28). A coop game cannot be paused (a pause of the host stops its whole network), so the window runs WITHOUT the pause: the original
-- machine of this file runs on the HOST (the host hero is the reference actor: route, events, relations, scenes). While the window is open every player of the group is protected on the host
-- (level.coop_set_harmless). The game clock keeps running during the window, so at the finish only the MISSING game minutes are added (arrival = start + the quoted time, or the real elapsed time
-- when that is longer). Started by lz_nm_beacons (coop_trip_launch) for a journey that the HOST starts; the other players are moved by lz_nm_beacons.coop_window_finished. A journey of a client,
-- a journey by vehicle and a host that cannot run the machine still use the old group journey of lz_nm_beacons. Outside coop nothing changes.
function impl.coop_harmless(ids, on)
    if not level.coop_set_harmless then return end
    for _, id in ipairs(ids or {}) do pcall(level.coop_set_harmless, id, on and true or false) end
end
function impl.coop_release(trip)
    if trip and trip.coop and not trip.coop.released then
        trip.coop.released=true
        impl.coop_harmless(trip.coop.group,false)
    end
end
function impl.coop_quote_for_finish(trip,reason)
    local c=trip.coop
    local ratio=reason=="complete" and 1 or trip.progress
    if not c or not c.t0 or not ratio or ratio<=0 then return end
    local elapsed=game.get_game_time():diffSec(c.t0)/60
    local copy={}
    for k,v in pairs(trip.quote) do copy[k]=v end
    copy.minutes=math.max(0,trip.quote.minutes*ratio-elapsed)/ratio
    trip.quote=copy
end
function coop_window_begin(id,group_ids,init_id)
    if alife()==nil or state.trip or not db.actor or not db.actor:alive() or not is_enabled() then return false end
    if state.coop_release then local r=state.coop_release;state.coop_release=nil;impl.coop_release(r.trip) end
    if pf_travel_scenes.busy() or game.has_active_tutorial() then return false end
    local vehicle,vehicle_error=pf_travel_vehicle.context(db.actor)
    if vehicle or vehicle_error then return false end
    if db.actor.bleeding>0 or db.actor.radiation>.10 then return false end
    local selected
    for _,beacon in ipairs(lz_nm_beacons.get_beacons()) do if beacon.id==tonumber(id) then selected=beacon;break end end
    local object=selected and alife():object(selected.id)
    if not object or not selected.same_level then return false end
    if not getFS():exist("$game_scripts$","pf_squad_route.script") then return false end
    local quote=pf_travel_route.quote(db.actor,object,lz_nm_beacons.get_travel_cost)
    if quote.distance<1 then return false end
    local delay=pf_travel_events.emission_delay()
    if delay==0 and not pf_travel_filter.ignores({kind="emission"}) then impl.message("emission_active");return false end
    local route
    local ok,reason=pcall(function()
        assert(pf_travel_route.landing(object),"no safe landing at beacon")
        route=pf_travel_route.build(db.actor,object,pf_squad_route)
    end)
    if not ok then printf("[pf_travel] coop window route: %s",tostring(reason));return false end
    get_hud():HidePdaMenu()
    state.trip={phase="launching",id=selected.id,name=lz_nm_beacons.beacon_name_for_utf8(selected.name),
        actor_id=db.actor:id(),route=route,quote=quote,progress=0,successful_bypasses=0,
        real_seconds=impl.real_seconds(route,nil),open_at=time_global_async()+700,
        coop={init=init_id,group=group_ids,t0=game.get_game_time()}}
    impl.coop_harmless(group_ids,true)
    local faded,why=pcall(function()
        if ixray_fadefx and ixray_fadefx.travel_effect then ixray_fadefx.travel_effect()
        else level.add_complex_effector("fade_in_out",105183) end
    end)
    state.trip.fade_owned=faded
    if not faded then printf("[pf_travel] launch fade: %s",tostring(why)) end
    return true
end
-- the window of a group journey: the same as impl.open, but without the tutorial that pauses the game
state.coop_orig_open=impl.open
function impl.open(trip)
    if not trip.coop then return state.coop_orig_open(trip) end
    if not db.actor or not db.actor:alive() then reset();return end
    local weight,maximum=pf_travel_route.capacity(db.actor)
    if weight>=maximum then reset();impl.message("overloaded");return end
    assert(not game.has_active_tutorial(),"another native sequence is active")
    trip.phase="scanning"
    trip.window=pf_travel_ui.open({points=trip.route.points,segment_lengths=trip.route.segment_lengths,
        level_name=level.name(),destination_name=trip.name,progress=0,game_minutes=0,wear_percent=0,
        view_width_m=impl.settings().map_view_width_m,
        vehicle=false,ignored_events=pf_travel_filter.snapshot(),weight=weight,capacity=maximum},impl.safe_action,impl.safe_tick)
    impl.start_route(trip)
end
state.coop_orig_finish=impl.finish
function impl.finish(reason)
    local trip=state.trip
    if not trip or not trip.coop or trip.finished then return state.coop_orig_finish(reason) end
    trip.coop.finishing=true
    state.result=nil
    pcall(impl.coop_quote_for_finish,trip,reason)
    state.coop_orig_finish(reason)
    local result=state.result
    if result then
        state.coop_release={at=time_global_async()+3500,trip=trip}
        local ok,err=pcall(function() lz_nm_beacons.coop_window_finished(trip.coop,result) end)
        if not ok then printf("[pf_travel] coop window finish: %s",tostring(err)) end
    else
        impl.coop_release(trip)
    end
end
state.coop_orig_cleanup=impl.cleanup
function impl.cleanup()
    local trip=state.trip
    local result=state.coop_orig_cleanup()
    if trip and trip.coop and not trip.coop.finishing then impl.coop_release(trip) end
    return result
end
state.coop_orig_update=impl.update
function impl.update()
    state.coop_orig_update()
    local r=state.coop_release
    if r and time_global_async()>=r.at then state.coop_release=nil;impl.coop_release(r.trip) end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (journey window without pause, step W1a): hunk 1/1 (end of the file)' $n $o $n

# Edit 29: SHARED RADIO BEACONS, step 4 (the same active lz_nm_beacons.script; it applies after edit 27): the journey of the HOST opens the window of ~pf-travel (edit 28), the other players are moved at its end. ADDITIVE: one block after the block of edit 27.
$o = @'
	return impl.coop_step7_cd2_left()
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	return impl.coop_step7_cd2_left()
end

-- COOP: the journey WINDOW, step W1a (edit 29; the machine itself is in ~pf-travel/pf_travel.script, edit 28). A journey that the HOST starts runs in the original window of ~pf-travel without the
-- pause of the game; the group is protected while it is open. FACT behind it: a pause of the host stops its whole network, so a pause is impossible in a coop game. When the window cannot be opened
-- (a client started the journey, a vehicle, no route) the old group journey above runs as before. At the end of the window the host is already moved by ~pf-travel; the other players get
-- a landing near the same place, the time of the road is already added, the cooldown goes to the clients. English texts for now.
impl.coop_step8_trip_launch = impl.coop_trip_launch
function impl.coop_trip_launch(trip, now)
	local opened = false
	if alife() ~= nil and db.actor and trip.init == db.actor:id() then
		local ok, result = pcall(function()
			local module = rawget(_G, "pf_travel")
			if not module or not module.coop_window_begin then return false end
			local ids = {}
			for id in pairs(trip.group) do table.insert(ids, id) end
			table.sort(ids)
			return module.coop_window_begin(trip.beacon, ids, trip.init)
		end)
		if ok and result == true then
			opened = true
		elseif not ok then
			impl.coop_beacon_log("[coop-beacons] journey window failed to start: " .. tostring(result))
		end
	end
	if opened then
		impl.coop_trip = nil
		impl.coop_beacon_log(string.format("[coop-beacons] journey %d: the window is open (host)", trip.no or 0))
		return
	end
	return impl.coop_step8_trip_launch(trip, now)
end

-- a journey is already under way in the window: no second one
impl.coop_step8_travel_start = impl.coop_travel_start
function impl.coop_travel_start(init_id, beacon_id)
	local module = rawget(_G, "pf_travel")
	if module and module.is_active and module.is_active() then
		impl.coop_say(init_id, "Co-op: a journey is already under way.")
		return false
	end
	return impl.coop_step8_travel_start(init_id, beacon_id)
end

-- HOST: safe places for `count` players near an arbitrary point (a stop of the road); none of them closer than 1.2 m to host_point (where the host stands)
function impl.coop_find_landings_near(point, count, host_point)
	local fake = { position = point, m_level_vertex_id = level.vertex_id(point), id = 65535 }
	local list = impl.coop_find_landings(fake, count + 1)
	local result = {}
	for _, p in ipairs(list) do
		local dx, dz = p.x - host_point.x, p.z - host_point.z
		if #result < count and (dx * dx + dz * dz >= 1.44 or math.abs(p.y - host_point.y) >= 1.5) then
			table.insert(result, p)
		end
	end
	return result
end

-- HOST: the window of a journey ended (called by ~pf-travel after the host was moved and the time added); coop = the group of that journey, result = the result of ~pf-travel
function coop_window_finished(coop, result)
	if alife() ~= nil and coop and result and result.x then
		local host_id = db.actor:id()
		local others = {}
		for _, id in ipairs(coop.group or {}) do
			if id ~= host_id then
				local obj
				pcall(function() obj = coop_actor.players()[id] end)
				if obj and obj:alive() then table.insert(others, id) end
			end
		end
		table.sort(others)
		local point = vector():set(result.x, result.y, result.z)
		local missing = 0
		if #others > 0 then
			local ok, list = pcall(impl.coop_find_landings_near, point, #others, point)
			if not ok then
				impl.coop_beacon_log("[coop-beacons] window landings failed: " .. tostring(list))
				list = {}
			end
			local records = {}
			for i, id in ipairs(others) do
				local p = list[i]
				if not p then
					p = point
					missing = missing + 1
				end
				table.insert(records, string.format("%d,%.3f,%.3f,%.3f", id, p.x, p.y, p.z))
			end
			impl.coop_trip_no = (impl.coop_trip_no or 0) + 1
			pcall(function() coop_net.send("bcntg", string.format("%d\29%.5f\29%s", impl.coop_trip_no, result.wear or 0, table.concat(records, "\30"))) end)
		end
		if (result.minutes or 0) > 0 then
			if surge_manager and surge_manager.get_surge_manager then
				surge_manager.get_surge_manager().time_forwarded = true
			end
			if psi_storm_manager and psi_storm_manager.get_psi_storm_manager then
				psi_storm_manager.get_psi_storm_manager().time_forwarded = true
			end
		end
		pcall(function()
			local module = rawget(_G, "pf_travel_cooldown")
			if not module or not module.remaining then return end
			local value, kind = module.remaining()
			if value and value > 0 then
				coop_net.send("bcncd", string.format("%.1f\29%s\29%.1f", value, tostring(kind or "travel"), impl.coop_epoch_seconds()))
			end
		end)
		impl.coop_beacon_log(string.format("[coop-beacons] window journey ended: %s, %d other player(s) moved (%d without own landing), %d game min added", tostring(result.reason), #others, missing, result.minutes or 0))
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 4: journey window of the host): hunk 1/1 (end block)' '-- COOP: the journey WINDOW, step W1a (edit 29; the machine itself is in ~pf-travel/pf_travel.script,' $o $n

# Edit 30: ~pf-travel/pf_travel.script: the beacon id of a window journey is remembered (step W1a fix). ADDITIVE: one block after the block of edit 28.
$o = @'
    if r and time_global_async()>=r.at then state.coop_release=nil;impl.coop_release(r.trip) end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if r and time_global_async()>=r.at then state.coop_release=nil;impl.coop_release(r.trip) end
end

-- COOP: (edit 30) the beacon of the journey is remembered, so that the other players land around it (lz_nm_beacons.coop_window_finished)
state.coop_step2_begin=coop_window_begin
function coop_window_begin(id,group_ids,init_id)
    local ok=state.coop_step2_begin(id,group_ids,init_id)
    if ok and state.trip and state.trip.coop then state.trip.coop.beacon=tonumber(id) end
    return ok
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (journey window, fix: remember the beacon): hunk 1/1 (end of the file)' $n $o $n

# Edit 31: SHARED RADIO BEACONS, step 4b (the same active lz_nm_beacons.script; it applies after edit 29): landings of the other players around the BEACON after a window journey. ADDITIVE: one block after the block of edit 29.
$o = @'
		impl.coop_beacon_log(string.format("[coop-beacons] window journey ended: %s, %d other player(s) moved (%d without own landing), %d game min added", tostring(result.reason), #others, missing, result.minutes or 0))
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		impl.coop_beacon_log(string.format("[coop-beacons] window journey ended: %s, %d other player(s) moved (%d without own landing), %d game min added", tostring(result.reason), #others, missing, result.minutes or 0))
	end
end

-- COOP: (edit 31) landings of the other players after a window journey. FACT (test of 2026-11-28, host log): every journey said "1 without own landing", the client always got the place of the host.
-- Likely cause (a hypothesis from the code): the check "no physics object stands here" ignores only the id given to the search; the search ran around a made-up centre (id 65535), so the beacon itself,
-- a physics object near the landing of the host, rejected every place. For a journey that reached the beacon the search now runs around the BEACON (its own id is ignored, as in the old group journey).
-- A stop on the road keeps the made-up centre (an unchanged search; when nothing is found the client still gets the place of the host and the log says so).
function impl.coop_find_landings_near(point, count, host_point)
	local center = impl.coop_window_object or { position = point, m_level_vertex_id = level.vertex_id(point), id = 65535 }
	local list = impl.coop_find_landings(center, count + 1)
	local result = {}
	for _, p in ipairs(list) do
		local dx, dz = p.x - host_point.x, p.z - host_point.z
		if #result < count and (dx * dx + dz * dz >= 1.44 or math.abs(p.y - host_point.y) >= 1.5) then
			table.insert(result, p)
		end
	end
	return result
end

impl.coop_step9_window_finished = coop_window_finished
function coop_window_finished(coop, result)
	impl.coop_window_object = nil
	pcall(function()
		if coop and coop.beacon and result and result.reason == "complete" then
			impl.coop_window_object = alife():object(coop.beacon, true)
		end
	end)
	local ok, err = pcall(impl.coop_step9_window_finished, coop, result)
	impl.coop_window_object = nil
	if not ok then impl.coop_beacon_log("[coop-beacons] window finish failed: " .. tostring(err)) end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 4b: landings around the beacon): hunk 1/1 (end block)' $n $o $n

# Edit 32: ~pf-travel/pf_travel.script: the journey window on EVERY machine of the group (step W1b): the host sends the route, the progress and the event (bcnwo, bcnwr, bcnwp, bcnwe, bcnwc), every player opens the same window, the starter chooses (client -> host: bcnwa). Needs the tags in coop_net.script (comes with the pack). ADDITIVE: one block after the block of edit 30.
$o = @'
    if ok and state.trip and state.trip.coop then state.trip.coop.beacon=tonumber(id) end
    return ok
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if ok and state.trip and state.trip.coop then state.trip.coop.beacon=tonumber(id) end
    return ok
end

-- COOP: the journey window on EVERY machine of the group (step W1b, edit 32). The HOST runs the machine and tells the others what the window shows (the route once, then the progress and
-- the event); every player of the group opens the same window (pf_travel_ui) and watches. Only the player who STARTED the journey chooses (stop / pass / fight / bypass): a client sends the choice
-- to the host (bcnwa), the host runs it as if its own button was pressed. The window of a player holds him in place (it is a dialog) and the host protects the whole group while it is open.
-- Messages (host -> clients): bcnwo (open: the header), bcnwr (the route, 25 points a message), bcnwp (progress), bcnwe (event), bcnwc (close). Client -> host: bcnwa.
-- Not asked of a vehicle journey yet (a journey by vehicle never gets here).
function impl.coop_send(tag,text) pcall(function() coop_net.send(tag,text) end) end

-- HOST: a journey number for the messages
state.coop_step3_begin=coop_window_begin
function coop_window_begin(id,group_ids,init_id)
    local ok=state.coop_step3_begin(id,group_ids,init_id)
    if ok and state.trip and state.trip.coop then
        state.coop_wno=(state.coop_wno or 0)+1
        state.trip.coop.no=state.coop_wno
    end
    return ok
end

-- HOST: every frame of a window journey: the route (once), the progress, the event; a journey whose starter left ends where it stands
function impl.coop_sync_host()
    local trip=state.trip
    local c=trip and trip.coop
    if not c or c.finishing or not c.no or not trip.window or not trip.route then return end
    local now=time_global_async()
    if not c.route_sent then
        c.route_sent=true
        local r=trip.route
        impl.coop_send("bcnwo",string.format("%d\29%d\29%d\29%.2f\29%.5f\29%.0f\29%d\29%s",c.no,trip.id,c.init,trip.quote.minutes,
            trip.quote.wear,impl.settings().map_view_width_m,#r.points,table.concat(c.group,",")))
        local i=1
        while i<=#r.points do
            local parts={}
            for k=i,math.min(#r.points,i+24) do
                local p=r.points[k]
                local length=k>1 and r.segment_lengths[k-1] or 0
                parts[#parts+1]=string.format("%.1f,%.1f,%.1f,%.2f;",p.x,p.y,p.z,length)
            end
            impl.coop_send("bcnwr",string.format("%d\29%s",c.no,table.concat(parts)))
            i=i+25
        end
        c.next_progress=0
        c.next_beat=0
    end
    local event=trip.event
    local event_changed=c.sent_event~=event
    local progress=trip.progress or 0
    if event_changed or c.sent_progress~=progress and now>=(c.next_progress or 0) or now>=(c.next_beat or 0) then
        c.next_progress=now+250
        c.next_beat=now+1000
        c.sent_progress=progress
        impl.coop_send("bcnwp",string.format("%d\29%.4f",c.no,progress))
    end
    if event_changed then
        c.sent_event=event
        if event then
            impl.coop_send("bcnwe",string.format("%d\29%s\29%s\29%.1f\29%.4f",c.no,tostring(event.kind),tostring(event.enemy_type or ""),
                event.chance or -1,event.object_progress or -1))
        else
            impl.coop_send("bcnwe",string.format("%d\29-",c.no))
        end
    end
    if c.init~=db.actor:id() and not c.starter_gone then
        local gone=true
        pcall(function() local o=coop_actor.players()[c.init];gone=not (o and o:alive()) end)
        if gone then c.starter_gone=true;trip.finish_reason=trip.finish_reason or "stop" end
    end
end
-- HOST: the window of a journey that a CLIENT started only shows; the choice comes from the client (coop_on_window_action)
state.coop_step3_safe_action=impl.safe_action
function impl.safe_action(action,window)
    local trip=state.trip
    if trip and trip.coop and trip.coop.init~=db.actor:id() then
        pcall(lz_nm_core.message,"Co-op: the player who started the journey chooses.")
        return
    end
    return state.coop_step3_safe_action(action,window)
end
function coop_on_window_action(actor_id,payload)
    if alife()==nil then return end
    local no,action=string.match(payload or "","^(%d+)\29([%a_]+)$")
    local trip=state.trip
    if not trip or not trip.coop or not trip.window or tonumber(no)~=trip.coop.no or tonumber(actor_id)~=trip.coop.init then return end
    if action~="stop" and action~="fight" and action~="pass" and action~="bypass" then return end
    state.coop_step3_safe_action(action,trip.window)
end
-- HOST: the end of the window (finish, cancel, death): the clients close theirs first, then they are moved
state.coop_step3_cleanup=impl.cleanup
function impl.cleanup()
    local trip=state.trip
    if trip and trip.coop and trip.coop.route_sent and not trip.coop.close_sent then
        trip.coop.close_sent=true
        impl.coop_send("bcnwc",tostring(trip.coop.no))
    end
    return state.coop_step3_cleanup()
end

-- CLIENT: the window of the group journey
function impl.coop_cw_close()
    state.coop_cw=nil
    local ui=rawget(_G,"pf_travel_ui")
    if ui and ui.close then pcall(ui.close) end
    pcall(level.remove_pp_effector,105183)
end
function coop_on_window_open(payload)
    if alife()~=nil or not db.actor then return end
    local no,beacon,init,minutes,wear,view,npoints,ids=string.match(payload or "",
        "^(%d+)\29(%d+)\29(%d+)\29([%d%.]+)\29([%d%.]+)\29([%d%.]+)\29(%d+)\29([%d,]*)$")
    if not no then return end
    impl.coop_cw_close()
    local mine=false
    for token in string.gmatch(ids,"%d+") do if tonumber(token)==db.actor:id() then mine=true end end
    if not mine or not db.actor:alive() then return end
    local now=time_global_async()
    state.coop_cw={no=tonumber(no),beacon=tonumber(beacon),init=tonumber(init),minutes=tonumber(minutes),wear=tonumber(wear),
        view=tonumber(view),npoints=tonumber(npoints),points={},lengths={},last=now,open_at=now+700,progress=0}
    pcall(function() get_hud():HidePdaMenu() end)
    pcall(function()
        if ixray_fadefx and ixray_fadefx.travel_effect then ixray_fadefx.travel_effect()
        else level.add_complex_effector("fade_in_out",105183) end
    end)
end
function coop_on_window_route(payload)
    local cw=state.coop_cw
    if alife()~=nil or not cw then return end
    local no,body=string.match(payload or "","^(%d+)\29(.*)$")
    if tonumber(no)~=cw.no then return end
    cw.last=time_global_async()
    for x,y,z,length in string.gmatch(body,"(%-?[%d%.]+),(%-?[%d%.]+),(%-?[%d%.]+),([%d%.]+);") do
        cw.points[#cw.points+1]={x=tonumber(x),y=tonumber(y),z=tonumber(z)}
        if #cw.points>1 then cw.lengths[#cw.points-1]=tonumber(length) end
    end
end
function coop_on_window_progress(payload)
    local cw=state.coop_cw
    if alife()~=nil or not cw then return end
    local no,progress=string.match(payload or "","^(%d+)\29([%d%.]+)$")
    if tonumber(no)~=cw.no then return end
    cw.last=time_global_async()
    cw.progress=tonumber(progress)
    cw.dirty_progress=true
end
function coop_on_window_event(payload)
    local cw=state.coop_cw
    if alife()~=nil or not cw then return end
    local no,kind,enemy_type,chance,object_progress=string.match(payload or "","^(%d+)\29([%w_]+)\29([%w_]*)\29(%-?[%d%.]+)\29(%-?[%d%.]+)$")
    if not no then no=string.match(payload or "","^(%d+)\29%-$") end
    if tonumber(no)~=cw.no then return end
    cw.last=time_global_async()
    if kind then
        local text_kind=(kind=="enemy" and enemy_type=="mutant") and "mutant" or kind
        local c,o=tonumber(chance),tonumber(object_progress)
        cw.event={kind=kind,enemy_type=enemy_type~="" and enemy_type or nil,title_id="pf_travel_"..text_kind.."_title",
            description_id="pf_travel_"..text_kind.."_description",chance=c and c>=0 and c or nil,progress=o and o>=0 and o or nil}
    else cw.event=false end
    cw.dirty_event=true
end
function coop_on_window_close(payload)
    if alife()~=nil then return end
    impl.coop_cw_close()
end
function impl.coop_cw_action(action,window)
    local cw=state.coop_cw
    if not cw or not db.actor then return end
    if action=="stop" or action=="fight" or action=="pass" or action=="bypass" then
        if cw.init==db.actor:id() then
            pcall(function() coop_net.send_host("bcnwa",string.format("%d\29%s",cw.no,action)) end)
        else
            pcall(lz_nm_core.message,"Co-op: the player who started the journey chooses.")
        end
    end
end
function impl.coop_client_tick()
    local cw=state.coop_cw
    if not cw then return end
    local now=time_global_async()
    if not db.actor or not db.actor:alive() or now-cw.last>20000 then impl.coop_cw_close();return end
    if not cw.window and #cw.points>=cw.npoints and now>=cw.open_at then
        local weight,maximum=0,1
        pcall(function() weight,maximum=pf_travel_route.capacity(db.actor) end)
        local name=""
        pcall(function() name=lz_nm_beacons.beacon_name_for_utf8(lz_nm_beacons.get_beacon_name(cw.beacon)) end)
        local ignored={}
        pcall(function() ignored=pf_travel_filter.snapshot() end)
        cw.weight,cw.maximum=weight,maximum
        local ok,result=pcall(function()
            return pf_travel_ui.open({points=cw.points,segment_lengths=cw.lengths,level_name=level.name(),destination_name=name,progress=0,
                game_minutes=0,wear_percent=0,view_width_m=cw.view,vehicle=false,ignored_events=ignored,weight=weight,capacity=maximum},impl.coop_cw_action)
        end)
        if not ok then
            printf("[pf_travel] coop client window: %s",tostring(result))
            impl.coop_cw_close()
            return
        end
        cw.window=result
        cw.dirty_progress=true
    end
    if cw.window then
        if cw.dirty_progress then
            cw.dirty_progress=false
            local p=cw.progress or 0
            local wear=0
            pcall(function() wear=pf_travel_route.adjusted_wear(db.actor,cw.wear)*100*p end)
            cw.window:set_progress(p,cw.minutes*p,wear,cw.weight or 0,cw.maximum or 1)
        end
        if cw.dirty_event then
            cw.dirty_event=false
            cw.window:set_event(cw.event or nil)
        end
    end
end
state.coop_step3_update=impl.update
function impl.update()
    state.coop_step3_update()
    local ok,err
    if alife()~=nil then ok,err=pcall(impl.coop_sync_host) else ok,err=pcall(impl.coop_client_tick) end
    if not ok and not state.coop_sync_err then state.coop_sync_err=true;printf("[pf_travel] coop window sync: %s",tostring(err)) end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (journey window on every machine, step W1b): hunk 1/1 (end of the file)' '-- COOP: the journey window on EVERY machine of the group (step W1b, edit 32). The HOST runs' $o $n

# Edit 33: SHARED RADIO BEACONS, step 4c (the same active lz_nm_beacons.script; it applies after edit 31): a journey started by a CLIENT also opens the window. ADDITIVE: one block after the block of edit 31.
$o = @'
	if not ok then impl.coop_beacon_log("[coop-beacons] window finish failed: " .. tostring(err)) end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if not ok then impl.coop_beacon_log("[coop-beacons] window finish failed: " .. tostring(err)) end
end

-- COOP: the journey WINDOW for a journey that a CLIENT started (step W1b, edit 33; the window itself is in ~pf-travel/pf_travel.script, edit 32). The host opens the window and shows it to the group;
-- the starter chooses from his own machine. A journey of the host is handled by the block of edit 29 above.
impl.coop_step10_trip_launch = impl.coop_trip_launch
function impl.coop_trip_launch(trip, now)
	if alife() ~= nil and db.actor and trip.init ~= db.actor:id() then
		local opened = false
		local ok, result = pcall(function()
			local module = rawget(_G, "pf_travel")
			if not module or not module.coop_window_begin then return false end
			local ids = {}
			for id in pairs(trip.group) do table.insert(ids, id) end
			table.sort(ids)
			return module.coop_window_begin(trip.beacon, ids, trip.init)
		end)
		if ok and result == true then
			opened = true
		elseif not ok then
			impl.coop_beacon_log("[coop-beacons] journey window (client) failed to start: " .. tostring(result))
		end
		if opened then
			impl.coop_trip = nil
			impl.coop_beacon_log(string.format("[coop-beacons] journey %d: the window is open (started by player %s)", trip.no or 0, tostring(trip.init)))
			return
		end
	end
	return impl.coop_step10_trip_launch(trip, now)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (shared beacons, step 4c: journey window for a client starter): hunk 1/1 (end block)' $n $o $n

# Edit 34: ~pf-travel/pf_travel.script: the journey window, fixes after the first test of step W1b: a smooth point on the route of a client (the host sends the speed of the point, the client moves it every frame), a message box with OK over the window for a player who does not choose. The new functions replace those of edit 32 (the later definition wins). ADDITIVE: one block after the block of edit 32.
$o = @'
    if not ok and not state.coop_sync_err then state.coop_sync_err=true;printf("[pf_travel] coop window sync: %s",tostring(err)) end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not ok and not state.coop_sync_err then state.coop_sync_err=true;printf("[pf_travel] coop window sync: %s",tostring(err)) end
end

-- COOP: the journey window, fixes after the first test of step W1b (edit 34). (1) The point on the route of a CLIENT jumped: the host sent the progress 4 times a second and the window animates
-- in 33 ms steps. Now the host also sends the speed of the point (0 when it stands: an event, the settings, the scan), the client moves the point every frame by that speed and pulls it softly to the
-- value of the host. (2) A player who is not the starter of the journey got only a news tip (it does not show over the window). Now a message box with the OK button is shown over the window.
-- The new functions replace the ones of edit 32 (the later definition wins); a client and the host must have the same version (they come together in the pack).
function impl.coop_notice(window)
    local text="\208\157\208\176\032\208\188\208\176\209\128\209\136\209\128\209\131\209\130\208\181\032\209\128\208\181\209\136\208\176\208\181\209\130\032\209\130\208\190\208\187\209\140\208\186\208\190\032\209\130\208\190\209\130\044\032\208\186\209\130\208\190\032\208\189\208\176\209\135\208\176\208\187\032\208\191\208\181\209\128\208\181\209\133\208\190\208\180\058\032\208\190\209\129\209\130\208\176\208\189\208\190\208\178\208\184\209\130\209\140\209\129\209\143\032\208\184\208\187\208\184\032\208\191\209\128\208\190\208\181\209\133\208\176\209\130\209\140\032\208\188\208\184\208\188\208\190\046"
    local ok=pcall(function()
        local shown=state.coop_notice
        if shown and shown.window==window and shown.open then return end
        if not shown or shown.window~=window then
            local box=CUIMessageBoxEx()
            window:Register(box,"coop_notice")
            window:AddCallback("coop_notice",ui_events.MESSAGE_BOX_OK_CLICKED,function() if state.coop_notice then state.coop_notice.open=false end end,window)
            shown={window=window,box=box,open=false}
            state.coop_notice=shown
        end
        shown.box:InitMessageBox("message_box_ok")
        shown.box:SetText(text)
        shown.box:ShowDialog(true)
        shown.open=true
    end)
    if not ok then pcall(lz_nm_core.message,"Co-op: only the player who started the journey chooses.") end
end
function impl.coop_notice_hide()
    local shown=state.coop_notice
    state.coop_notice=nil
    if shown and shown.open then pcall(function() shown.box:HideDialog() end) end
end
function impl.coop_sync_host()
    local trip=state.trip
    local c=trip and trip.coop
    if not c or c.finishing or not c.no or not trip.window or not trip.route then return end
    local now=time_global_async()
    if not c.route_sent then
        c.route_sent=true
        local r=trip.route
        impl.coop_send("bcnwo",string.format("%d\29%d\29%d\29%.2f\29%.5f\29%.0f\29%d\29%s",c.no,trip.id,c.init,trip.quote.minutes,
            trip.quote.wear,impl.settings().map_view_width_m,#r.points,table.concat(c.group,",")))
        local i=1
        while i<=#r.points do
            local parts={}
            for k=i,math.min(#r.points,i+24) do
                local p=r.points[k]
                local length=k>1 and r.segment_lengths[k-1] or 0
                parts[#parts+1]=string.format("%.1f,%.1f,%.1f,%.2f;",p.x,p.y,p.z,length)
            end
            impl.coop_send("bcnwr",string.format("%d\29%s",c.no,table.concat(parts)))
            i=i+25
        end
        c.next_progress=0
        c.next_beat=0
    end
    local event=trip.event
    local event_changed=c.sent_event~=event
    local progress=trip.progress or 0
    local moving=trip.phase=="travelling" and not trip.event and not trip.finish_reason and not trip.window.settings_open
        and (not trip.window.is_ready or trip.window:is_ready())
    local speed=moving and 1/math.max(.1,trip.real_seconds or 1) or 0
    if event_changed or c.sent_speed~=speed or c.sent_progress~=progress and now>=(c.next_progress or 0) or now>=(c.next_beat or 0) then
        c.next_progress=now+250
        c.next_beat=now+1000
        c.sent_progress=progress
        c.sent_speed=speed
        impl.coop_send("bcnwp",string.format("%d\29%.4f\29%.5f",c.no,progress,speed))
    end
    if event_changed then
        c.sent_event=event
        if event then
            impl.coop_send("bcnwe",string.format("%d\29%s\29%s\29%.1f\29%.4f",c.no,tostring(event.kind),tostring(event.enemy_type or ""),
                event.chance or -1,event.object_progress or -1))
        else
            impl.coop_send("bcnwe",string.format("%d\29-",c.no))
        end
    end
    if c.init~=db.actor:id() and not c.starter_gone then
        local gone=true
        pcall(function() local o=coop_actor.players()[c.init];gone=not (o and o:alive()) end)
        if gone then c.starter_gone=true;trip.finish_reason=trip.finish_reason or "stop" end
    end
end
function coop_on_window_progress(payload)
    local cw=state.coop_cw
    if alife()~=nil or not cw then return end
    local no,progress,speed=string.match(payload or "","^(%d+)\29([%d%.]+)\29?([%d%.]*)$")
    if tonumber(no)~=cw.no then return end
    cw.last=time_global_async()
    cw.hp=tonumber(progress)
    cw.hspeed=tonumber(speed) or 0
    cw.htime=cw.last
end
function impl.coop_cw_close()
    state.coop_cw=nil
    impl.coop_notice_hide()
    local ui=rawget(_G,"pf_travel_ui")
    if ui and ui.close then pcall(ui.close) end
    pcall(level.remove_pp_effector,105183)
end
function impl.coop_cw_action(action,window)
    local cw=state.coop_cw
    if not cw or not db.actor then return end
    if action=="stop" or action=="fight" or action=="pass" or action=="bypass" then
        if cw.init==db.actor:id() then
            pcall(function() coop_net.send_host("bcnwa",string.format("%d\29%s",cw.no,action)) end)
        else
            impl.coop_notice(window)
        end
    end
end
function impl.safe_action(action,window)
    local trip=state.trip
    if trip and trip.coop and trip.coop.init~=db.actor:id() then
        if action=="stop" or action=="fight" or action=="pass" or action=="bypass" then impl.coop_notice(window) end
        return
    end
    return state.coop_step3_safe_action(action,window)
end
state.coop_step4_cleanup=impl.cleanup
function impl.cleanup()
    impl.coop_notice_hide()
    return state.coop_step4_cleanup()
end
function impl.coop_client_tick()
    local cw=state.coop_cw
    if not cw then return end
    local now=time_global_async()
    if not db.actor or not db.actor:alive() or now-cw.last>20000 then impl.coop_cw_close();return end
    if not cw.window and #cw.points>=cw.npoints and now>=cw.open_at then
        local weight,maximum=0,1
        pcall(function() weight,maximum=pf_travel_route.capacity(db.actor) end)
        local name=""
        pcall(function() name=lz_nm_beacons.beacon_name_for_utf8(lz_nm_beacons.get_beacon_name(cw.beacon)) end)
        local ignored={}
        pcall(function() ignored=pf_travel_filter.snapshot() end)
        cw.weight,cw.maximum=weight,maximum
        local ok,result=pcall(function()
            return pf_travel_ui.open({points=cw.points,segment_lengths=cw.lengths,level_name=level.name(),destination_name=name,progress=0,
                game_minutes=0,wear_percent=0,view_width_m=cw.view,vehicle=false,ignored_events=ignored,weight=weight,capacity=maximum},impl.coop_cw_action)
        end)
        if not ok then
            printf("[pf_travel] coop client window: %s",tostring(result))
            impl.coop_cw_close()
            return
        end
        cw.window=result
        cw.frame_at=now
    end
    if cw.window then
        if cw.dirty_event then
            cw.dirty_event=false
            cw.window:set_event(cw.event or nil)
        end
        local dt=math.max(0,now-(cw.frame_at or now))/1000
        cw.frame_at=now
        local hp=cw.hp or 0
        local target=hp
        if (cw.hspeed or 0)>0 and not cw.event then target=math.min(1,hp+cw.hspeed*math.max(0,now-(cw.htime or now))/1000) end
        local cp=cw.cp or target
        if cw.event or math.abs(target-cp)>.05 then cp=target else cp=cp+(target-cp)*math.min(1,dt*6) end
        cw.cp=cp
        local wear=0
        pcall(function() wear=pf_travel_route.adjusted_wear(db.actor,cw.wear)*100*cp end)
        cw.window:set_progress(cp,cw.minutes*cp,wear,cw.weight or 0,cw.maximum or 1)
    end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (journey window fixes: smooth point, notice box): hunk 1/1 (end of the file)' '-- COOP: the journey window, fixes after the first test of step W1b (edit 34). (1) The point' $o $n

# Edit 35: ~pf-travel/pf_travel.script: a journey BY CAR in the window (the host drives; the route is sent to the clients after the planning, the fuel of the car, no teleport of the passengers). The new functions replace those of edits 32 and 34 (the later definition wins). ADDITIVE: one block after the block of the previous edit.
$o = @'
        cw.window:set_progress(cp,cw.minutes*cp,wear,cw.weight or 0,cw.maximum or 1)
    end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        cw.window:set_progress(cp,cw.minutes*cp,wear,cw.weight or 0,cw.maximum or 1)
    end
end

-- COOP: a journey BY CAR in the window (edit 35, step 1: the HOST drives; the other players sit in the same car). The same window of ~pf-travel for everybody; the route search, the stops and the jump of the car run
-- on the host (the engine runs them on the machine of the driver, CarTravel.cpp: cartravel1 lifted the pause and the single-player gates). The clients get the route only after the host has planned it (the car window
-- first shows "planning" on the host), plus the fuel of the car. The other players are NOT teleported: they sit in the car. The jump of the car shows how it looks for the passengers (a hypothesis: the car may glide
-- across the map for a moment on a client instead of jumping). The new functions replace those of edits 32 and 34 (the later definition wins).
function coop_vehicle_error()
    if not db.actor or not db.actor.IsInCar or not db.actor:IsInCar() then return "car_unavailable" end
    local vehicle,err=pf_travel_vehicle.context(db.actor)
    if vehicle then return nil end
    return err or "car_unavailable"
end
state.coop_step4_begin=coop_window_begin
function coop_window_begin(id,group_ids,init_id)
    local in_car=false
    pcall(function() in_car=db.actor and db.actor.IsInCar and db.actor:IsInCar() end)
    if not in_car then return state.coop_step4_begin(id,group_ids,init_id) end
    if alife()==nil or state.trip or not db.actor or not db.actor:alive() or not is_enabled() then return false end
    if state.coop_release then local r=state.coop_release;state.coop_release=nil;impl.coop_release(r.trip) end
    if pf_travel_scenes.busy() or game.has_active_tutorial() then return false end
    local vehicle,vehicle_error=pf_travel_vehicle.context(db.actor)
    if not vehicle then if vehicle_error then impl.message(vehicle_error) end return false end
    if db.actor.bleeding>0 or db.actor.radiation>.10 then return false end
    local selected
    for _,beacon in ipairs(lz_nm_beacons.get_beacons()) do if beacon.id==tonumber(id) then selected=beacon;break end end
    local object=selected and alife():object(selected.id)
    if not object or not selected.same_level then return false end
    local quote=pf_travel_route.quote(db.actor,object,lz_nm_beacons.get_travel_cost)
    if quote.distance<1 then return false end
    local delay=pf_travel_events.emission_delay()
    if delay==0 and not pf_travel_filter.ignores({kind="emission"}) then impl.message("emission_active");return false end
    local p=db.actor:position();local q=object.position
    local route={points={{x=p.x,y=p.y,z=p.z},{x=q.x,y=q.y,z=q.z}},segment_lengths={quote.distance},total=quote.distance}
    get_hud():HidePdaMenu()
    state.trip={phase="launching",id=selected.id,name=lz_nm_beacons.beacon_name_for_utf8(selected.name),vehicle=vehicle,
        actor_id=db.actor:id(),route=route,quote=quote,progress=0,successful_bypasses=0,
        real_seconds=impl.real_seconds(route,vehicle),open_at=time_global_async()+700,
        coop={init=init_id,group=group_ids,t0=game.get_game_time(),car=true,beacon=tonumber(id)}}
    impl.coop_harmless(group_ids,true)
    local faded,why=pcall(function()
        if ixray_fadefx and ixray_fadefx.travel_effect then ixray_fadefx.travel_effect()
        else level.add_complex_effector("fade_in_out",105183) end
    end)
    state.trip.fade_owned=faded
    if not faded then printf("[pf_travel] launch fade: %s",tostring(why)) end
    return true
end
state.coop_step4_open=impl.open
function impl.open(trip)
    if not (trip.coop and trip.vehicle) then return state.coop_step4_open(trip) end
    if not db.actor or not db.actor:alive() then reset();return end
    assert(not game.has_active_tutorial(),"another native sequence is active")
    local weight,maximum=pf_travel_route.capacity(db.actor)
    trip.phase="planning"
    trip.window=pf_travel_ui.open({points=trip.route.points,segment_lengths=trip.route.segment_lengths,
        level_name=level.name(),destination_name=trip.name,progress=0,game_minutes=0,wear_percent=0,
        view_width_m=impl.settings().map_view_width_m,
        vehicle=true,ignored_events=pf_travel_filter.snapshot(),weight=weight,capacity=maximum,
        fuel=trip.vehicle.fuel,tank=trip.vehicle.tank},impl.safe_action,impl.safe_tick)
    trip.planning_started=time_global_async();trip.window:set_preparing(true)
    local object=alife():object(trip.id)
    local status,detail=nil,nil
    if object then status,detail=pf_travel_vehicle.begin_route(trip.vehicle,object) end
    if status~="pending" then
        impl.cleanup()
        if detail=="not_driver" then
            pcall(lz_nm_core.message,"Co-op: only the driver can start a journey by car.")
        else
            impl.message(status=="car_engine_off" and status or (status=="no_parking" and "car_no_parking" or "no_route"))
        end
    end
end
function impl.coop_sync_host()
    local trip=state.trip
    local c=trip and trip.coop
    if not c or c.finishing or not c.no or not trip.window or not trip.route then return end
    -- a car journey: the route is the real one only after the planning (before that it is a straight placeholder)
    if trip.vehicle and (trip.phase=="planning" or trip.phase=="launching") then return end
    local now=time_global_async()
    if not c.route_sent then
        c.route_sent=true
        local r=trip.route
        local extra=""
        if trip.vehicle then
            extra=string.format("\29%.4f\29%.4f\29%.6f",trip.vehicle.fuel or 0,trip.vehicle.tank or 0,r.total/1000*(trip.vehicle.rate or 0))
        end
        impl.coop_send("bcnwo",string.format("%d\29%d\29%d\29%.2f\29%.5f\29%.0f\29%d\29%s%s",c.no,trip.id,c.init,trip.quote.minutes,
            trip.quote.wear,impl.settings().map_view_width_m,#r.points,table.concat(c.group,","),extra))
        local i=1
        while i<=#r.points do
            local parts={}
            for k=i,math.min(#r.points,i+24) do
                local p=r.points[k]
                local length=k>1 and r.segment_lengths[k-1] or 0
                parts[#parts+1]=string.format("%.1f,%.1f,%.1f,%.2f;",p.x,p.y,p.z,length)
            end
            impl.coop_send("bcnwr",string.format("%d\29%s",c.no,table.concat(parts)))
            i=i+25
        end
        c.next_progress=0
        c.next_beat=0
    end
    local event=trip.event
    local event_changed=c.sent_event~=event
    local progress=trip.progress or 0
    local moving=trip.phase=="travelling" and not trip.event and not trip.finish_reason and not trip.window.settings_open
        and (not trip.window.is_ready or trip.window:is_ready())
    local speed=moving and 1/math.max(.1,trip.real_seconds or 1) or 0
    if event_changed or c.sent_speed~=speed or c.sent_progress~=progress and now>=(c.next_progress or 0) or now>=(c.next_beat or 0) then
        c.next_progress=now+250
        c.next_beat=now+1000
        c.sent_progress=progress
        c.sent_speed=speed
        impl.coop_send("bcnwp",string.format("%d\29%.4f\29%.5f",c.no,progress,speed))
    end
    if event_changed then
        c.sent_event=event
        if event then
            impl.coop_send("bcnwe",string.format("%d\29%s\29%s\29%.1f\29%.4f",c.no,tostring(event.kind),tostring(event.enemy_type or ""),
                event.chance or -1,event.object_progress or -1))
        else
            impl.coop_send("bcnwe",string.format("%d\29-",c.no))
        end
    end
    if c.init~=db.actor:id() and not c.starter_gone then
        local gone=true
        pcall(function() local o=coop_actor.players()[c.init];gone=not (o and o:alive()) end)
        if gone then c.starter_gone=true;trip.finish_reason=trip.finish_reason or "stop" end
    end
end
function coop_on_window_open(payload)
    if alife()~=nil or not db.actor then return end
    local no,beacon,init,minutes,wear,view,npoints,ids,fuel,tank,burn=string.match(payload or "",
        "^(%d+)\29(%d+)\29(%d+)\29([%d%.]+)\29([%d%.]+)\29([%d%.]+)\29(%d+)\29([%d,]*)\29?([%d%.]*)\29?([%d%.]*)\29?([%d%.]*)$")
    if not no then return end
    impl.coop_cw_close()
    local mine=false
    for token in string.gmatch(ids,"%d+") do if tonumber(token)==db.actor:id() then mine=true end end
    if not mine or not db.actor:alive() then return end
    local now=time_global_async()
    state.coop_cw={no=tonumber(no),beacon=tonumber(beacon),init=tonumber(init),minutes=tonumber(minutes),wear=tonumber(wear),
        view=tonumber(view),npoints=tonumber(npoints),points={},lengths={},last=now,open_at=now+700,progress=0}
    if fuel and fuel~="" and tank and tank~="" and burn and burn~="" then
        state.coop_cw.vehicle={fuel=tonumber(fuel),tank=tonumber(tank),burn=tonumber(burn)}
    end
    pcall(function() get_hud():HidePdaMenu() end)
    pcall(function()
        if ixray_fadefx and ixray_fadefx.travel_effect then ixray_fadefx.travel_effect()
        else level.add_complex_effector("fade_in_out",105183) end
    end)
end
function impl.coop_client_tick()
    local cw=state.coop_cw
    if not cw then return end
    local now=time_global_async()
    if not db.actor or not db.actor:alive() or now-cw.last>20000 then impl.coop_cw_close();return end
    if not cw.window and #cw.points>=cw.npoints and now>=cw.open_at then
        local weight,maximum=0,1
        pcall(function() weight,maximum=pf_travel_route.capacity(db.actor) end)
        local name=""
        pcall(function() name=lz_nm_beacons.beacon_name_for_utf8(lz_nm_beacons.get_beacon_name(cw.beacon)) end)
        local ignored={}
        pcall(function() ignored=pf_travel_filter.snapshot() end)
        cw.weight,cw.maximum=weight,maximum
        local v=cw.vehicle
        local ok,result=pcall(function()
            return pf_travel_ui.open({points=cw.points,segment_lengths=cw.lengths,level_name=level.name(),destination_name=name,progress=0,
                game_minutes=0,wear_percent=0,view_width_m=cw.view,vehicle=v~=nil,ignored_events=ignored,weight=weight,capacity=maximum,
                fuel=v and v.fuel or nil,tank=v and v.tank or nil},impl.coop_cw_action)
        end)
        if not ok then
            printf("[pf_travel] coop client window: %s",tostring(result))
            impl.coop_cw_close()
            return
        end
        cw.window=result
        cw.frame_at=now
    end
    if cw.window then
        if cw.dirty_event then
            cw.dirty_event=false
            cw.window:set_event(cw.event or nil)
        end
        local dt=math.max(0,now-(cw.frame_at or now))/1000
        cw.frame_at=now
        local hp=cw.hp or 0
        local target=hp
        if (cw.hspeed or 0)>0 and not cw.event then target=math.min(1,hp+cw.hspeed*math.max(0,now-(cw.htime or now))/1000) end
        local cp=cw.cp or target
        if cw.event or math.abs(target-cp)>.05 then cp=target else cp=cp+(target-cp)*math.min(1,dt*6) end
        cw.cp=cp
        local v=cw.vehicle
        local wear=0
        if not v then pcall(function() wear=pf_travel_route.adjusted_wear(db.actor,cw.wear)*100*cp end) end
        cw.window:set_progress(cp,cw.minutes*cp,wear,cw.weight or 0,cw.maximum or 1,
            v and math.max(0,v.fuel-v.burn*cp) or nil,v and v.tank or nil)
    end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (journey window by car): hunk 1/1 (end of the file)' '-- COOP: a journey BY CAR in the window (edit 35, step 1: the HOST drives; the other players' $o $n

# Edit 36: lz_nm_beacons.script: the rules of a journey BY CAR (the driver starts, everybody sits in the same car, no mixed group, the passengers are not moved at the end). Needs the engine patch cartravel1. ADDITIVE: one block after the block of the previous edit.
$o = @'
	return impl.coop_step10_trip_launch(trip, now)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	return impl.coop_step10_trip_launch(trip, now)
end

-- COOP: a journey BY CAR in the window (edit 36, step 1: the HOST drives; the engine side is cartravel1, the window is in ~pf-travel/pf_travel.script, edit 35). The rules: the journey is started by the DRIVER;
-- everybody alive must sit in the SAME car (up to the seats of the car), nobody may be on foot; a mixed group (some in the car, some outside) is refused. For now only the host can drive such a journey
-- (a client behind the wheel is the next step: the route and the jump of the car are made on the machine of the driver). The other players are not moved at the end: they sit in the car.
function impl.coop_travel_check()
	local actor = db.actor
	if not actor or not actor:alive() then return false, "Co-op: you cannot travel now." end
	if actor.bleeding > 0 then return false, "lz_nm_beacon_bleeding" end
	if actor.radiation > 0.10 then return false, "lz_nm_beacon_radiation" end
	local in_car = false
	pcall(function() in_car = actor.IsInCar and actor:IsInCar() end)
	if not in_car then
		local ok, weight, maximum = pcall(function() return pf_travel_route.capacity(actor) end)
		if ok and weight and maximum and weight >= maximum then return false, "pf_travel_overloaded" end
	end
	return true, ""
end

-- the id of the car the player sits in (nil: on foot); the host sees it for every player
function impl.coop_car_of(obj)
	local id
	pcall(function()
		if obj:IsInCar() then
			local vehicle = obj:get_attached_vehicle()
			id = vehicle and vehicle:id() or nil
		end
	end)
	return id
end

impl.coop_step11_travel_start = impl.coop_travel_start
function impl.coop_travel_start(init_id, beacon_id)
	local players = impl.coop_players_alive()
	local init_car, any_car
	for _, p in ipairs(players) do
		local car = impl.coop_car_of(p.obj)
		if car then any_car = true end
		if p.id == init_id then init_car = car end
	end
	local radius = impl.COOP_GROUP_RADIUS
	local car_mode = false
	if init_car then
		if init_id ~= db.actor:id() then
			impl.coop_say(init_id, "Co-op: for now a journey by car can be started only by the host behind the wheel.")
			return false
		end
		for _, p in ipairs(players) do
			if impl.coop_car_of(p.obj) ~= init_car then
				impl.coop_say_all(string.format("Co-op: everybody must sit in the same car for a journey by car (%s does not).", tostring(p.obj:name())))
				return false
			end
		end
		local module = rawget(_G, "pf_travel")
		local err = module and module.coop_vehicle_error and module.coop_vehicle_error() or nil
		if err then
			impl.coop_say(init_id, "pf_travel_" .. err)
			return false
		end
		car_mode = true
		impl.COOP_GROUP_RADIUS = 1000
	elseif any_car then
		impl.coop_say(init_id, "Co-op: a journey on foot: everybody must leave the car first (or everybody must sit in one car and the driver starts it).")
		return false
	end
	local ok, result = pcall(impl.coop_step11_travel_start, init_id, beacon_id)
	impl.COOP_GROUP_RADIUS = radius
	if not ok then error(result, 0) end
	if result and car_mode and impl.coop_trip then impl.coop_trip.car = true end
	return result
end

impl.coop_step11_trip_launch = impl.coop_trip_launch
function impl.coop_trip_launch(trip, now)
	if not trip.car then return impl.coop_step11_trip_launch(trip, now) end
	local ok, result = pcall(function()
		local module = rawget(_G, "pf_travel")
		if not module or not module.coop_window_begin then return false end
		local ids = {}
		for id in pairs(trip.group) do table.insert(ids, id) end
		table.sort(ids)
		return module.coop_window_begin(trip.beacon, ids, trip.init)
	end)
	impl.coop_trip = nil
	if ok and result == true then
		impl.coop_beacon_log(string.format("[coop-beacons] journey %d: the window by car is open (host drives)", trip.no or 0))
	else
		impl.coop_beacon_log("[coop-beacons] journey by car did not start: " .. tostring(result))
		impl.coop_say_all("Co-op: the journey by car could not start.")
	end
end

-- the passengers are not moved at the end of a journey by car: they sit in the car, which the host has moved
impl.coop_step11_window_finished = coop_window_finished
function coop_window_finished(coop, result)
	if coop and coop.car then
		local copy = {}
		for k, v in pairs(coop) do copy[k] = v end
		copy.group = { db.actor:id() }
		impl.coop_beacon_log("[coop-beacons] window journey by car ended: the passengers travel in the car")
		return impl.coop_step11_window_finished(copy, result)
	end
	return impl.coop_step11_window_finished(coop, result)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (journey by car): hunk 1/1 (end of the file)' '-- COOP: a journey BY CAR in the window (edit 36, step 1: the HOST drives; the engine side' $o $n

# Edit 37: ~pf-travel/pf_travel.script: the window of a journey BY CAR reaches the clients. Edit 35 replaced coop_window_begin for a car and skipped the wrapper of edit 32 that gives the journey its number (trip.coop.no); without a number the host sent nothing to the clients (no window, no fade). The number is given here.
$o = @'
        cw.window:set_progress(cp,cw.minutes*cp,wear,cw.weight or 0,cw.maximum or 1,
            v and math.max(0,v.fuel-v.burn*cp) or nil,v and v.tank or nil)
    end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        cw.window:set_progress(cp,cw.minutes*cp,wear,cw.weight or 0,cw.maximum or 1,
            v and math.max(0,v.fuel-v.burn*cp) or nil,v and v.tank or nil)
    end
end

-- COOP: (edit 37) the window of a journey BY CAR reaches the clients. Edit 35 replaced coop_window_begin for a car and so skipped the wrapper of edit 32 that gives the journey its number (trip.coop.no);
-- with no number the host sends nothing to the clients (no window, no fade). The number is given here, once, for a car journey that has none yet (a journey on foot already got it).
state.coop_car_no_begin=coop_window_begin
function coop_window_begin(id,group_ids,init_id)
    local ok=state.coop_car_no_begin(id,group_ids,init_id)
    local trip=state.trip
    if ok and trip and trip.coop and trip.vehicle and not trip.coop.no then
        state.coop_wno=(state.coop_wno or 0)+1
        trip.coop.no=state.coop_wno
    end
    return ok
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (journey by car: the number of the journey for the clients): hunk 1/1 (end of the file)' $n $o $n

# Edit 38: ~pf-travel/pf_travel_vehicle.script: a car must not land inside a radio beacon. FACT (host log 2026-11-29): the car stood 1.79 m from the world object of the beacon after the jump; its hits shook the car on the clients and blew it up. ADDITIVE: one block at the end of the file (a later definition of landing replaces the original one).
$filesVehicle = @((Join-Path $GameDir 'ixr_addons\~pf-travel\scripts\pf_travel_vehicle.script'))
$o = @'
function fuel_at(context,route,progress)
    return math.max(0,context.fuel-route.total*progress/1000*context.rate),context.tank
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function fuel_at(context,route,progress)
    return math.max(0,context.fuel-route.total*progress/1000*context.rate),context.tank
end

-- COOP: (edit 38) the car must not land inside a radio beacon. FACT (test of 2026-11-29, host log): after the jump the car stood 1.79 m (centre to centre) from lz_nm_radio_beacon_world, a PHYSICAL object;
-- its hits (type Strike) shook the car on the clients and later blew it up. The original landing checks the static geometry only (car:travel_probe). The new landing asks the original one and, if a beacon is closer than
-- state.coop_beacon_clear metres, tries other points of the same road (back along the route, then a little forward) and takes the first point that the engine accepts and that is far enough.
-- Nothing near a beacon = the answer of the original landing, unchanged. Any error = the answer of the original landing. Runs on the machine that drives (the host).
state.coop_landing_orig=landing
state.coop_beacon_clear=5
local function coop_land_log(text)
    pcall(function()
        local f=io.open(getFS():update_path("$logs$","coop_lua.log"),"a")
        if f then f:write(tostring(text).."\n") f:close() end
    end)
end
local function coop_beacon_positions()
    local list={}
    if alife()==nil then return list end
    pcall(function()
        for _,b in ipairs(lz_nm_beacons.get_beacons() or {}) do
            local so=alife():object(b.id)
            if so then list[#list+1]=vector():set(so.position.x,so.position.y,so.position.z) end
        end
    end)
    return list
end
local function coop_beacon_gap(point,list)
    local gap
    for _,b in ipairs(list) do
        local d=math.sqrt((point.x-b.x)^2+(point.z-b.z)^2)
        if not gap or d<gap then gap=d end
    end
    return gap
end
function landing(context,route,progress,complete,target)
    local best=state.coop_landing_orig(context,route,progress,complete,target)
    if not best or best.stay or target then return best end
    local ok,result=pcall(function()
        local list=coop_beacon_positions()
        local gap=coop_beacon_gap(best.point,list)
        if not gap or gap>=state.coop_beacon_clear then return best end
        local _,car=impl.object(context,db.actor)
        if not car then return best end
        -- X-Ray: forward = (-sin(yaw), cos(yaw)) in x,z (see the original landing above)
        local fx,fz=-math.sin(best.yaw),math.cos(best.yaw)
        for _,d in ipairs({3,4.5,6,8,10,12,-3,-4.5,-6}) do
            local p=vector():set(best.point.x-fx*d,best.point.y,best.point.z-fz*d)
            local probe=car:travel_probe(p,best.yaw)
            if probe then
                local floor=probe.floor or p
                local f=vector():set(floor.x,floor.y,floor.z)
                local g=coop_beacon_gap(f,list)
                if not g or g>=state.coop_beacon_clear then
                    coop_land_log(string.format("[coop-beacons] landing moved away from a beacon: gap %.2f m -> %.2f m (shift %.1f m along the route)",gap,g or -1,d))
                    return {point=f,yaw=best.yaw,ratio=best.ratio}
                end
            end
        end
        coop_land_log(string.format("[coop-beacons] landing: a beacon is %.2f m away, no better point found, the original landing is kept",gap))
        return best
    end)
    if ok and result then return result end
    if not ok then coop_land_log("[coop-beacons] landing check failed: "..tostring(result)) end
    return best
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesVehicle 'pf_travel_vehicle.script (car landing away from a beacon): hunk 1/1 (end of the file)' $n $o $n

# Edit 39: a journey BY CAR driven by a CLIENT, step 1 (the route is searched by the machine of the driver; the host shows the window to the group). Three files: ~pf-travel/pf_travel_vehicle.script (the proxy of the car), ~pf-travel/pf_travel.script (the question to the driver and the answers, the window), lz_nm_beacons.script (the client may start). Needs the tags cagq/cagr/cagp in coop_net.script (comes with the pack). ADDITIVE: one block at the end of each file; a later definition replaces the earlier one.
$o = @'
    if not ok then coop_land_log("[coop-beacons] landing check failed: "..tostring(result)) end
    return best
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not ok then coop_land_log("[coop-beacons] landing check failed: "..tostring(result)) end
    return best
end

-- COOP: (edit 39) a car driven by a CLIENT, step 1 (the route). The engine functions of a journey (route search, probe, move) work only on the machine of the DRIVER (CarTravel.cpp: IsMyCar), and the machine
-- of the driver owns the physics of the car. So the host, who runs the journey, asks the machine of the driver to do them: this file gives the host a PROXY of the car (impl.object returns it when the context
-- has .remote = the player id of the driver). The proxy sends the route search to the driver (pf_travel.coop_agent_call) and returns the answer through the same functions that the original code calls
-- (travel_route_begin / travel_route_step / travel_route_cancel); everything else goes to the real car of the host. The jump itself (probe / move) is the next step: for now settle() of such a car does nothing.
state.coop_context_orig=context
function context(actor)
    local forced=state.coop_forced_context
    if forced then state.coop_forced_context=nil;return forced end
    return state.coop_context_orig(actor)
end
function coop_force_context(vehicle) state.coop_forced_context=vehicle end
local function coop_remote_car(context,real)
    local methods={}
    function methods.travel_route_begin(self,goal,radius)
        local rr={t0=time_global_async()}
        context.remote_route=rr
        local args=string.format("%.3f,%.3f,%.3f,%.1f",goal.x,goal.y,goal.z,radius)
        local module=rawget(_G,"pf_travel")
        local ok,err=pcall(module.coop_agent_call,context.remote,"rbegin",args,function(kind,fields,points)
            if context.remote_route~=rr then return end
            if kind=="ready" then
                rr.ready={status="ready",points=points,width=tonumber(fields[1]) or 0,length=tonumber(fields[2]) or 0,
                    expanded=tonumber(fields[3]) or 0,retries=0,parking_distance=tonumber(fields[4]) or 0}
            else
                rr.error=(kind=="no_parking") and "no_parking" or "no_route"
                rr.detail=(kind=="timeout") and "agent_timeout" or tostring(fields[1] or kind)
            end
        end)
        if not ok then
            coop_land_log("[coop-beacons] car driven by a client: the route request failed: "..tostring(err))
            return {status="invalid_vehicle",detail="agent"}
        end
        return {status="pending",detail=""}
    end
    function methods.travel_route_step(self)
        local rr=context.remote_route
        if not rr then return {status="invalid_vehicle",detail="no_request"} end
        if rr.error then
            if rr.detail=="not_driver" and not rr.said then
                rr.said=true
                pcall(lz_nm_core.message,"Co-op: only the driver can start a journey by car.")
            end
            return {status=rr.error,detail=rr.detail}
        end
        if rr.ready then return rr.ready end
        return {status="pending",phase=0,expanded=0,candidate=0,validated=0,retries=0,goals=0,last_failure="",bad_x=0,bad_y=0,bad_z=0}
    end
    function methods.travel_route_cancel(self)
        context.remote_route=nil
        local module=rawget(_G,"pf_travel")
        pcall(module.coop_agent_call,context.remote,"rcancel","",nil)
    end
    return setmetatable({},{
        __index=function(_,key)
            if key=="engine_running" then return true end
            local method=methods[key]
            if method then return method end
            local value=real[key]
            if type(value)=="function" then return function(_,...) return value(real,...) end end
            return value
        end,
        __newindex=function(_,key,value) real[key]=value end})
end
state.coop_object_orig=impl.object
function impl.object(context,actor)
    local object,car=state.coop_object_orig(context,actor)
    if object and car and context and context.remote then return object,coop_remote_car(context,car) end
    return object,car
end
state.coop_settle_orig=settle
function settle(context,landing,route)
    if context and context.remote then
        coop_land_log("[coop-beacons] a car driven by a client: the jump of the car is not made yet (next step), the journey ends without a move")
        return nil
    end
    return state.coop_settle_orig(context,landing,route)
end
state.coop_landing_solo_orig=landing
function landing(context,route,progress,complete,target)
    -- the landing away from a beacon (edit 38) is a COOP rule: in a solo game the landing of the original mod stays as it is
    if IsGameTypeSingle and IsGameTypeSingle() then return state.coop_landing_orig(context,route,progress,complete,target) end
    return state.coop_landing_solo_orig(context,route,progress,complete,target)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesVehicle 'pf_travel_vehicle.script (car driven by a client: proxy of the car): hunk 1/1 (end of the file)' '-- COOP: (edit 39) a car driven by a CLIENT, step 1 (the route). The engine functions of a' $o $n
$o = @'
state.coop_car_no_begin=coop_window_begin
function coop_window_begin(id,group_ids,init_id)
    local ok=state.coop_car_no_begin(id,group_ids,init_id)
    local trip=state.trip
    if ok and trip and trip.coop and trip.vehicle and not trip.coop.no then
        state.coop_wno=(state.coop_wno or 0)+1
        trip.coop.no=state.coop_wno
    end
    return ok
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
state.coop_car_no_begin=coop_window_begin
function coop_window_begin(id,group_ids,init_id)
    local ok=state.coop_car_no_begin(id,group_ids,init_id)
    local trip=state.trip
    if ok and trip and trip.coop and trip.vehicle and not trip.coop.no then
        state.coop_wno=(state.coop_wno or 0)+1
        trip.coop.no=state.coop_wno
    end
    return ok
end

-- COOP: (edit 39) a journey BY CAR driven by a CLIENT, step 1 (the route). The host runs the journey, but the route search of a car runs on the machine of its DRIVER (the engine runs it only there).
-- The host asks the driver ("cagq" to all clients, the driver id is inside), the driver answers ("cagr", the points in "cagp" chunks). The car of the host side is a proxy (see ~pf-travel/pf_travel_vehicle.script, edit 39).
-- Messages: host -> clients cagq: driver\29req\29op\29args (op: ctx = the data of the car, rbegin = search the route "x,y,z,radius", rcancel);
-- client -> host cagr: req\29kind\29fields... (kind: ok / ready / an error code); cagp: req\29x,y,z;x,y,z;... (the points of a ready route, 25 per message, BEFORE the "ready" answer).
state.coop_ag_seq=state.coop_ag_seq or 0
state.coop_ag_pending=state.coop_ag_pending or {}
local function ag_log(text)
    pcall(function()
        local f=io.open(getFS():update_path("$logs$","coop_lua.log"),"a")
        if f then f:write(tostring(text).."\n") f:close() end
    end)
end
local function ag_split(text)
    local list={}
    for field in string.gmatch((text or "").."\29","([^\29]*)\29") do list[#list+1]=field end
    return list
end
-- HOST: ask the driver; callback(kind,fields,points) is called once ("timeout" when the driver does not answer)
function coop_agent_call(driver_id,op,args,callback)
    state.coop_ag_seq=state.coop_ag_seq+1
    local req=state.coop_ag_seq
    state.coop_ag_pending[req]={driver=tonumber(driver_id),op=op,cb=callback,t=time_global_async(),points={}}
    impl.coop_send("cagq",string.format("%d\29%d\29%s\29%s",tonumber(driver_id),req,op,args or ""))
    return req
end
local function ag_try_finish(req,p)
    if p.final and #p.points>=p.need then
        state.coop_ag_pending[req]=nil
        if p.cb then pcall(p.cb,p.final.kind,p.final.fields,p.points) end
    end
end
-- HOST: an answer of the driver (coop_net: cagr)
function coop_on_agent_reply(actor_id,payload)
    if alife()==nil then return end
    local f=ag_split(payload)
    local req=tonumber(f[1])
    local p=req and state.coop_ag_pending[req]
    if not p or p.driver~=tonumber(actor_id) then return end
    local kind=f[2] or "?"
    local rest={}
    for i=3,#f do rest[#rest+1]=f[i] end
    if kind=="ready" then
        p.final={kind=kind,fields=rest}
        p.need=tonumber(rest[5]) or 0
        ag_try_finish(req,p)
    else
        state.coop_ag_pending[req]=nil
        if p.cb then pcall(p.cb,kind,rest,nil) end
    end
end
-- HOST: the points of a route of the driver (coop_net: cagp)
function coop_on_agent_points(actor_id,payload)
    if alife()==nil then return end
    local req,body=string.match(payload or "","^(%d+)\29(.*)$")
    req=tonumber(req)
    local p=req and state.coop_ag_pending[req]
    if not p or p.driver~=tonumber(actor_id) then return end
    for x,y,z in string.gmatch(body,"([%-%d%.]+),([%-%d%.]+),([%-%d%.]+);") do
        p.points[#p.points+1]={x=tonumber(x),y=tonumber(y),z=tonumber(z)}
    end
    ag_try_finish(req,p)
end
-- CLIENT: send an answer to the host
function impl.coop_agent_send(req,...)
    local parts={tostring(req)}
    for _,v in ipairs({...}) do parts[#parts+1]=tostring(v) end
    coop_net.send_host("cagr",table.concat(parts,"\29"))
end
function impl.coop_agent_car()
    if not db.actor or not db.actor:IsInCar() then return nil end
    local object=db.actor:get_attached_vehicle()
    return object,object and object:get_car()
end
function impl.coop_agent_run(req,op,args)
    if op=="ctx" then
        local v,err=pf_travel_vehicle.context(db.actor)
        if not v then impl.coop_agent_send(req,err or "car_unavailable");return end
        impl.coop_agent_send(req,"ok",v.id,v.name,v.section,v.class,v.rate,v.base_chance,v.fuel,v.tank,v.start.x,v.start.y,v.start.z)
    elseif op=="rbegin" then
        local x,y,z,radius=string.match(args or "","^([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%d%.]+)$")
        local object,car=impl.coop_agent_car()
        if not x or not car then impl.coop_agent_send(req,"car_unavailable","bad_request");return end
        local result=car:travel_route_begin(vector():set(tonumber(x),tonumber(y),tonumber(z)),tonumber(radius))
        ag_log(string.format("[coop-beacons] car agent: route search for the host: status=%s detail=%s",tostring(result.status),tostring(result.detail)))
        if result.status~="pending" then impl.coop_agent_send(req,result.status,result.detail or "");return end
        state.coop_ag_job={req=req,t0=time_global_async()}
    elseif op=="rcancel" then
        local _,car=impl.coop_agent_car()
        if car then car:travel_route_cancel() end
        state.coop_ag_job=nil
    end
end
-- CLIENT: a request of the host (coop_net: cagq); only the driver named in it answers
function coop_on_agent_request(payload)
    if alife()~=nil or not db.actor then return end
    local f=ag_split(payload)
    local driver,req,op=tonumber(f[1]),tonumber(f[2]),f[3]
    if not driver or driver~=db.actor:id() or not req or not op then return end
    local ok,err=pcall(impl.coop_agent_run,req,op,f[4] or "")
    if not ok then
        ag_log("[coop-beacons] car agent failed: "..tostring(err))
        impl.coop_agent_send(req,"car_unavailable","agent_error")
    end
end
-- CLIENT: the route search runs over many frames; when it is over, the points go to the host
function impl.coop_agent_poll(job,now)
    local _,car=impl.coop_agent_car()
    if not car or now-job.t0>80000 then
        if car then car:travel_route_cancel() end
        state.coop_ag_job=nil
        impl.coop_agent_send(job.req,"no_route","agent_timeout")
        return
    end
    local result=car:travel_route_step()
    if result.status=="pending" then return end
    state.coop_ag_job=nil
    if result.status~="ready" then impl.coop_agent_send(job.req,result.status,result.detail or "");return end
    local points=result.points
    local n=#points
    local i=1
    while i<=n do
        local parts={}
        for k=i,math.min(n,i+24) do parts[#parts+1]=string.format("%.2f,%.2f,%.2f;",points[k].x,points[k].y,points[k].z) end
        coop_net.send_host("cagp",string.format("%d\29%s",job.req,table.concat(parts)))
        i=i+25
    end
    impl.coop_agent_send(job.req,"ready",result.width or 0,result.length or 0,result.expanded or 0,result.parking_distance or 0,n)
    ag_log(string.format("[coop-beacons] car agent: the route (%d points) is sent to the host",n))
end
function impl.coop_agent_tick()
    local now=time_global_async()
    if alife()~=nil then
        for req,p in pairs(state.coop_ag_pending) do
            if now-p.t>((p.op=="rbegin") and 90000 or 10000) then
                state.coop_ag_pending[req]=nil
                if p.cb then pcall(p.cb,"timeout",{},nil) end
            end
        end
    elseif state.coop_ag_job then
        local job=state.coop_ag_job
        local ok,err=pcall(impl.coop_agent_poll,job,now)
        if not ok then
            ag_log("[coop-beacons] car agent poll failed: "..tostring(err))
            state.coop_ag_job=nil
            impl.coop_agent_send(job.req,"no_route","agent_error")
        end
    end
end
state.coop_ag_prev_update=impl.update
function impl.update()
    state.coop_ag_prev_update()
    local ok,err=pcall(impl.coop_agent_tick)
    if not ok and not state.coop_ag_err then state.coop_ag_err=true;printf("[pf_travel] car agent tick: %s",tostring(err)) end
end
-- HOST: the DRIVER of the car is a client: the data of the car come from him, then the usual car window of edit 35 is opened with that data
state.coop_ag_prev_begin=coop_window_begin
function coop_window_begin(id,group_ids,init_id)
    local in_car=false
    pcall(function() in_car=db.actor and db.actor.IsInCar and db.actor:IsInCar() end)
    if not in_car or alife()==nil or not db.actor or not init_id or tonumber(init_id)==db.actor:id() then
        return state.coop_ag_prev_begin(id,group_ids,init_id)
    end
    if state.trip or state.coop_ag_begin or not db.actor:alive() or not is_enabled() then return false end
    state.coop_ag_begin={t=time_global_async()}
    coop_agent_call(init_id,"ctx","",function(kind,f)
        state.coop_ag_begin=nil
        local v
        if kind=="ok" then
            v={id=tonumber(f[1]),name=f[2],section=f[3],class=f[4],rate=tonumber(f[5]),base_chance=tonumber(f[6]),fuel=tonumber(f[7]),
                tank=tonumber(f[8]),start={x=tonumber(f[9]),y=tonumber(f[10]),z=tonumber(f[11])},remote=tonumber(init_id)}
        end
        local started=false
        if v and v.id and v.rate and v.base_chance and v.fuel and v.tank and v.start.x and v.start.y and v.start.z then
            pf_travel_vehicle.coop_force_context(v)
            local ok2,res=pcall(state.coop_ag_prev_begin,id,group_ids,init_id)
            pf_travel_vehicle.coop_force_context(nil)
            started=ok2 and res==true
            if not ok2 then ag_log("[coop-beacons] car journey (the driver is a client) failed to start: "..tostring(res)) end
        end
        if started then
            ag_log(string.format("[coop-beacons] car journey: the driver is player %s, the window by car is open (the route comes from his car)",tostring(init_id)))
        else
            ag_log("[coop-beacons] car journey (the driver is a client) did not start: "..tostring(kind))
            pcall(lz_nm_beacons.coop_agent_failed,init_id,kind)
        end
    end)
    return true
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (car driven by a client: route from the driver, window): hunk 1/1 (end of the file)' $n $o $n
$o = @'
	return impl.coop_step11_window_finished(coop, result)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	return impl.coop_step11_window_finished(coop, result)
end

-- COOP: a journey BY CAR driven by a CLIENT, step 1 (edit 39; the route comes from the car of the client, see ~pf-travel/pf_travel.script). The rules of edit 36 stay (everybody sits in the same car, the starter is the driver),
-- but the refusal "only the host" is gone. The data of the car are asked from the driver itself (pf_travel.coop_agent_call), so the check of the car is made there. A text for the starter and for all when the car cannot start.
function coop_agent_failed(init_id, kind)
	local text = "Co-op: the car cannot start the journey (" .. tostring(kind) .. ")."
	if kind == "car_engine_off" then text = "Co-op: the engine of the car is off."
	elseif kind == "car_moving" then text = "Co-op: the car must stand still."
	elseif kind == "car_empty" then text = "Co-op: the car has no fuel."
	elseif kind == "timeout" then text = "Co-op: the driver did not answer, the journey by car was not started." end
	impl.coop_say(init_id, text)
	impl.coop_say_all("Co-op: the journey by car could not start.")
end

function impl.coop_travel_start(init_id, beacon_id)
	local players = impl.coop_players_alive()
	local init_car, any_car
	for _, p in ipairs(players) do
		local car = impl.coop_car_of(p.obj)
		if car then any_car = true end
		if p.id == init_id then init_car = car end
	end
	local radius = impl.COOP_GROUP_RADIUS
	local car_mode = false
	if init_car then
		for _, p in ipairs(players) do
			if impl.coop_car_of(p.obj) ~= init_car then
				impl.coop_say_all(string.format("Co-op: everybody must sit in the same car for a journey by car (%s does not).", tostring(p.obj:name())))
				return false
			end
		end
		if init_id == db.actor:id() then
			local module = rawget(_G, "pf_travel")
			local err = module and module.coop_vehicle_error and module.coop_vehicle_error() or nil
			if err then
				impl.coop_say(init_id, "pf_travel_" .. err)
				return false
			end
		end
		car_mode = true
		impl.COOP_GROUP_RADIUS = 1000
	elseif any_car then
		impl.coop_say(init_id, "Co-op: a journey on foot: everybody must leave the car first (or everybody must sit in one car and the driver starts it).")
		return false
	end
	local ok, result = pcall(impl.coop_step11_travel_start, init_id, beacon_id)
	impl.COOP_GROUP_RADIUS = radius
	if not ok then error(result, 0) end
	if result and car_mode and impl.coop_trip then impl.coop_trip.car = true end
	return result
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (car driven by a client: the client may start): hunk 1/1 (end of the file)' '-- COOP: a journey BY CAR driven by a CLIENT, step 1 (edit 39; the route comes from the car of the client' $o $n

# Edit 40: lz_nm_beacons.script: the reason why a car driven by a client cannot start is a string id of ~pf-travel (the same text as for the host, in the language of the player). Replaces the function of edit 39.
$o = @'
function coop_agent_failed(init_id, kind)
	local text = "Co-op: the car cannot start the journey (" .. tostring(kind) .. ")."
	if kind == "car_engine_off" then text = "Co-op: the engine of the car is off."
	elseif kind == "car_moving" then text = "Co-op: the car must stand still."
	elseif kind == "car_empty" then text = "Co-op: the car has no fuel."
	elseif kind == "timeout" then text = "Co-op: the driver did not answer, the journey by car was not started." end
	impl.coop_say(init_id, text)
	impl.coop_say_all("Co-op: the journey by car could not start.")
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function coop_agent_failed(init_id, kind)
	-- COOP: (edit 40) the reason is a string id of ~pf-travel: it is translated on the machine of the player, like the messages of the host
	local known = { car_engine_off = true, car_moving = true, car_empty = true, car_unsupported = true, car_unavailable = true }
	impl.coop_say(init_id, "pf_travel_" .. (known[kind] and kind or "car_unavailable"))
	impl.coop_say_all("Co-op: the journey by car could not start.")
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script (car driven by a client: the reason of a refusal as a string id): hunk 1/1' '-- COOP: (edit 40) the reason is a string id' $o $n


# Edit 41: a journey BY CAR driven by a CLIENT, step 2 (the jump). The host probes the landing on its copy of the car, the machine of the DRIVER makes the move (op "move"); the end of the journey waits for the answer.
$o = @'
    return state.coop_landing_solo_orig(context,route,progress,complete,target)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    return state.coop_landing_solo_orig(context,route,progress,complete,target)
end


-- COOP: (edit 41) a car driven by a CLIENT, step 2 (the jump). The probing of the landing runs on the host (its copy of the car, with the whole A-Life: nothing changes there); only the MOVE of the car is made
-- by the machine of the driver (it owns the physics: the engine accepts travel_move only there, CarTravel.cpp). settle() sends the move to the driver and waits for the answer: it stops the journey end with the
-- error "coop-wait" (impl.finish of ~pf-travel/pf_travel.script catches it and calls the end again the next frame). While the move is on its way, landing() returns the SAME landing (a new probe after the move
-- would meet the car itself and its passengers at the new place). The answer gives the final position and the fuel; the server records of the car and of the people in it get the new vertices.

-- the fuel of the car of the DRIVER is known from his data (context.fuel); the copy of the car on this machine is not asked
state.coop_object_fuel_orig=impl.object
function impl.object(context,actor)
    local object,car=state.coop_object_fuel_orig(context,actor)
    if object and car and context and context.remote and context.fuel then
        return object,setmetatable({},{
            __index=function(_,key)
                if key=="fuel" then return context.fuel end
                local value=car[key]
                if type(value)=="function" then return function(_,...) return value(car,...) end end
                return value
            end,
            __newindex=function(_,key,value) car[key]=value end})
    end
    return object,car
end
state.coop_landing_remote_orig=landing
function landing(context,route,progress,complete,target)
    local move=context and context.remote and context.remote_move
    if move and (move.pending or move.done or move.failed) then return move.landing end
    return state.coop_landing_remote_orig(context,route,progress,complete,target)
end
local function coop_sync_records(context,f)
    pcall(function()
        local lvid,gvid=tonumber(f[5]),tonumber(f[6])
        local car=alife():object(context.id)
        if car then pcall(function() car.position=vector():set(tonumber(f[2]),tonumber(f[3]),tonumber(f[4])) end) end
        if lvid and gvid and lvid<4294967295 then
            for _,id in ipairs({context.id,context.remote,db.actor:id()}) do
                local so=alife():object(id)
                if so then so.m_level_vertex_id=lvid;so.m_game_vertex_id=gvid end
            end
        end
    end)
end
state.coop_settle_remote_orig=settle
function settle(context,landing,route)
    if not (context and context.remote) then return state.coop_settle_remote_orig(context,landing,route) end
    local move=context.remote_move
    if move and move.done then context.remote_move=nil;return move.settlement end
    if move and move.failed then context.remote_move=nil;return nil end
    if move and move.pending then error("coop-wait",0) end
    local object=impl.object(context,db.actor)
    if not object then return end
    local used=route.total*landing.ratio/1000*context.rate
    if used>math.max(0,context.fuel)+.000001 then return end
    if landing.stay then
        local p=object:position()
        return {fuel=used,fuel_remaining=context.fuel,x=p.x,y=p.y,z=p.z,ratio=landing.ratio}
    end
    local rr={t=time_global_async(),landing=landing,pending=true}
    context.remote_move=rr
    local module=rawget(_G,"pf_travel")
    local args=string.format("%.4f,%.4f,%.4f,%.6f,%.6f",landing.point.x,landing.point.y,landing.point.z,landing.yaw,used)
    local ok,err=pcall(module.coop_agent_call,context.remote,"move",args,function(kind,f)
        if context.remote_move~=rr then return end
        rr.pending=nil
        local x,y,z=tonumber(f[2]),tonumber(f[3]),tonumber(f[4])
        if kind=="ok" and x and y and z then
            rr.done=true
            rr.settlement={fuel=used,fuel_remaining=tonumber(f[1]) or math.max(0,context.fuel-used),x=x,y=y,z=z,ratio=landing.ratio}
            coop_land_log(string.format("[coop-beacons] car driven by a client: the driver moved the car to (%.1f, %.1f, %.1f)",x,y,z))
            coop_sync_records(context,f)
        else
            rr.failed=true
            coop_land_log("[coop-beacons] car driven by a client: the move of the car failed: "..tostring(kind).." "..tostring(f[1]))
        end
    end)
    if not ok then
        context.remote_move=nil
        coop_land_log("[coop-beacons] car driven by a client: the move request failed: "..tostring(err))
        return nil
    end
    error("coop-wait",0)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesVehicle 'pf_travel_vehicle.script (car driven by a client: the move is made by the driver): hunk 1/1 (end of the file)' '-- COOP: (edit 41) a car driven by a CLIENT, step 2' $o $n
$o = @'
            pcall(lz_nm_beacons.coop_agent_failed,init_id,kind)
        end
    end)
    return true
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
            pcall(lz_nm_beacons.coop_agent_failed,init_id,kind)
        end
    end)
    return true
end


-- COOP: (edit 41) a journey BY CAR driven by a CLIENT, step 2 (the jump). (1) The driver's machine makes the move of its car (op "move": x,y,z,yaw,fuel used); it answers with the fuel left, the new position
-- and the vertices (the host writes them into the server records). (2) The end of the journey on the host (impl.finish) waits while the move is on its way: settle() of ~pf-travel/pf_travel_vehicle.script
-- stops it with the error "coop-wait", the end is called again on the next frame by the same code that called it the first time (the tick of the window).
state.coop_ag_run_prev=impl.coop_agent_run
function impl.coop_agent_run(req,op,args)
    if op~="move" then return state.coop_ag_run_prev(req,op,args) end
    local x,y,z,yaw,used=string.match(args or "","^([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+)$")
    local object,car=impl.coop_agent_car()
    if not x or not car then impl.coop_agent_send(req,"car_unavailable","bad_request");return end
    local moved=car:travel_move(vector():set(tonumber(x),tonumber(y),tonumber(z)),tonumber(yaw))
    ag_log(string.format("[coop-beacons] car agent: move of the car to (%s, %s, %s): %s",x,y,z,tostring(moved)))
    if not moved then impl.coop_agent_send(req,"move_failed","engine");return end
    car.fuel=math.max(0,car.fuel-tonumber(used))
    local p=object:position()
    impl.coop_agent_send(req,"ok",car.fuel,p.x,p.y,p.z,object:level_vertex_id(),object:game_vertex_id())
end
state.coop_ag_prev_finish=impl.finish
function impl.finish(reason)
    local trip=state.trip
    local vehicle=trip and not trip.finished and trip.vehicle
    if not (vehicle and vehicle.remote) then return state.coop_ag_prev_finish(reason) end
    local move=vehicle.remote_move
    if move and move.pending then return end
    local ok,err=pcall(state.coop_ag_prev_finish,reason)
    if ok then return end
    if tostring(err):find("coop-wait",1,true) then
        if state.trip then state.trip.finished=false end
        return
    end
    error(err,0)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesTravel 'pf_travel.script (car driven by a client: the move is made by the driver, the end waits): hunk 1/1 (end of the file)' '-- COOP: (edit 41) a journey BY CAR driven by a CLIENT, step 2' $o $n

# Edit 42: the English texts "Co-op: ..." of the group journey become ids of strings (configs\text\rus|eng\zz_pf_coop_messages.xml, files of the pack).
# The text is made on the machine that shows it, in the language of that player. A text with arguments is "id\29arg1\29arg2" (impl.coop_text, the host sends it as it is).
# Every old text is a final text of edits 18-41 (checked on the fork), so on a clean copy the chain gives the same result in memory.
$fB42 = $filesBeacons[0]
$fT42 = $filesTravel[0]
$fV42 = $filesVehicle[0]
$o = @'
-- HOST: a text of the game (or an English text) for everybody / for one player
function impl.coop_say_all(text)
	core.message(text)
	pcall(function() coop_net.send("bcnmsg", text) end)
end

function impl.coop_say(actor_id, text)
	if db.actor and tonumber(actor_id) == db.actor:id() then
		core.message(text)
	else
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: (edit 42) a text of the game with arguments is "id\29arg1\29arg2": it is translated and formatted HERE, on the machine that shows it (the language of that player).
-- A text without the separator is passed as it is (an id of a string, or a ready text).
function impl.coop_text(payload)
	payload = tostring(payload or "")
	if not string.find(payload, "\29", 1, true) then return payload end
	local parts = {}
	for part in string.gmatch(payload .. "\29", "([^\29]*)\29") do parts[#parts + 1] = part end
	local id = table.remove(parts, 1)
	local ok, text = pcall(string.format, game.translate_string(id), unpack(parts))
	if ok and text then return text end
	return id
end

-- HOST: a text of the game (the id of a string, with arguments if needed: impl.coop_text) for everybody / for one player
function impl.coop_say_all(text)
	core.message(impl.coop_text(text))
	pcall(function() coop_net.send("bcnmsg", text) end)
end

function impl.coop_say(actor_id, text)
	if db.actor and tonumber(actor_id) == db.actor:id() then
		core.message(impl.coop_text(text))
	else
'@
$n = $n.Replace("`r`n", "`n")
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_text, coop_say_all, coop_say' 'function impl.coop_text(payload)' $o $n
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_on_message' 'then core.message(impl.coop_text(payload)) end' 'if payload and payload ~= "" then core.message(payload) end' 'if payload and payload ~= "" then core.message(impl.coop_text(payload)) end'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_on_message_to' 'then core.message(impl.coop_text(text)) end' 'if who and text and tonumber(who) == db.actor:id() then core.message(text) end' 'if who and text and tonumber(who) == db.actor:id() then core.message(impl.coop_text(text)) end'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_client_no_beacon' '"coop_pf_client_no_beacon"' '"Co-op: a client cannot place a radio beacon yet."' '"coop_pf_client_no_beacon"'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_cannot_travel' '"coop_pf_cannot_travel"' '"Co-op: you cannot travel now."' '"coop_pf_cannot_travel"' 2
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_leave_vehicle' '"coop_pf_leave_vehicle"' '"Co-op: leave the vehicle first (a journey by vehicle is not ready yet)."' '"coop_pf_leave_vehicle"'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_busy_prepare' '"coop_pf_busy_prepare"' '"Co-op: a journey is already being prepared."' '"coop_pf_busy_prepare"'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_group_far' '"coop_pf_group_far\29"' 'string.format("Co-op: the whole group must stand within %d m of the player who starts the journey (too far: %s).", impl.COOP_GROUP_RADIUS, tostring(p.obj:name()))' '"coop_pf_group_far\29" .. tostring(impl.COOP_GROUP_RADIUS) .. "\29" .. tostring(p.obj:name())'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_cancel_cannot' '"coop_pf_cancel_cannot"' '"Co-op: the journey was cancelled: a player cannot go now."' '"coop_pf_cancel_cannot"'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_cancel_noanswer' '"coop_pf_cancel_noanswer\29"' '"Co-op: the journey was cancelled: no answer from " .. tostring(missing.obj:name()) .. "."' '"coop_pf_cancel_noanswer\29" .. tostring(missing.obj:name())'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_busy_underway' '"coop_pf_busy_underway"' '"Co-op: a journey is already under way."' '"coop_pf_busy_underway"'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_only_host_driver' '"coop_pf_only_host_driver"' '"Co-op: for now a journey by car can be started only by the host behind the wheel."' '"coop_pf_only_host_driver"'
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_same_car' '"coop_pf_same_car\29"' 'string.format("Co-op: everybody must sit in the same car for a journey by car (%s does not).", tostring(p.obj:name()))' '"coop_pf_same_car\29" .. tostring(p.obj:name())' 2
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_foot_leave_car' '"coop_pf_foot_leave_car"' '"Co-op: a journey on foot: everybody must leave the car first (or everybody must sit in one car and the driver starts it)."' '"coop_pf_foot_leave_car"' 2
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): coop_pf_car_failed' '"coop_pf_car_failed"' '"Co-op: the journey by car could not start."' '"coop_pf_car_failed"' 2
Plan-Literal $fB42 'lz_nm_beacons.script (texts as ids): the comment about the texts' 'The texts are string ids (coop_pf_*' 'The texts "Co-op: ..." are English for now.' 'The texts are string ids (coop_pf_*, configs\text\rus|eng\zz_pf_coop_messages.xml); a text with arguments is "id\29arg1\29arg2" (impl.coop_text).'
Plan-Literal $fT42 'pf_travel.script (texts as ids): coop_pf_not_ready' '"coop_pf_not_ready"' '"Co-op: the beacon journey is not ready yet."' '"coop_pf_not_ready"'
Plan-Literal $fT42 'pf_travel.script (texts as ids): coop_pf_starter_chooses' '"coop_pf_starter_chooses"' '"Co-op: the player who started the journey chooses."' '"coop_pf_starter_chooses"' 2
Plan-Literal $fT42 'pf_travel.script (texts as ids): coop_pf_only_starter_chooses' '"coop_pf_only_starter_chooses"' '"Co-op: only the player who started the journey chooses."' '"coop_pf_only_starter_chooses"'
Plan-Literal $fT42 'pf_travel.script (texts as ids): coop_pf_only_driver' '"coop_pf_only_driver"' '"Co-op: only the driver can start a journey by car."' '"coop_pf_only_driver"'
Plan-Literal $fV42 'pf_travel_vehicle.script (texts as ids): coop_pf_only_driver' '"coop_pf_only_driver"' '"Co-op: only the driver can start a journey by car."' '"coop_pf_only_driver"'


# Edit 43 (M75a): the ENCYCLOPEDIA of the group is shared (the story is shared). An article that opens for one player (host or client, any source) opens for all.
# (a) coop_enc.script (new file, ours): the host runs the real Cord code for its own pickups and for the pickups that a client reports, watches its player for the info portions that open articles (the list is read from the Cord config),
#     broadcasts every new one to all clients; a new or respawned player gets the set back; the news of a story document is shown to everybody.
# (b) coop_actor.script: callback.on_item_take of the local player (every machine), a call at the bind of the local player, a call every frame (throttled inside).
# No Cord file is edited. Markers are short texts that exist only after the edit (no later edit may change them).
# coop_actor.script ships in the pack (already edited there). Absent = skipped; another version = skipped WITH a warning (install_coop.ps1 does its dry run BEFORE it copies the pack, an older pack must not stop it).
function Plan-LiteralPackFile([string]$file, [string]$label, [string]$marker, [string]$old, [string]$new) {
    if (-not (Test-Path -LiteralPath $file)) { Write-Host "[SKIP]    $label (file not there: the pack brings it already edited)"; return }
    $text = Get-CurrentText $file
    if ($text.Contains($marker)) { Write-Host "[ALREADY] $label"; return }
    $n = 0
    $pos = 0
    while (($pos = $text.IndexOf($old, $pos, [System.StringComparison]::Ordinal)) -ge 0) { $n++; $pos += $old.Length }
    if ($n -ne 1) { Write-Host "[SKIP]    $label : another version of the file (text found $n times). WARNING: take coop_actor.script from the pack of the same day"; return }
    $pending[$file] = $text.Replace($old, $new)
    Write-Host "[WILL]    $label"
}
# A whole file that is ours: new, or (when it is there with another text) replaced; the old one is saved as .bak_coop by the writer below.
function Plan-NewFile([string]$file, [string]$label, [string]$text) {
    $dir = Split-Path -Parent $file
    if (-not (Test-Path -LiteralPath $dir)) { Write-Host "[MISSING] $label : folder not found: $dir"; $script:problems++; return }
    if (Test-Path -LiteralPath $file) {
        $current = Get-CurrentText $file
        if ($current -ceq $text) { Write-Host "[ALREADY] $label"; return }
        $pending[$file] = $text
        Write-Host "[WILL]    $label (the file is there with another text: replaced)"
        return
    }
    $pending[$file] = $text
    Write-Host "[WILL]    $label (new file)"
}
$fE43 = Join-Path $GameDir 'gamedata\scripts\coop_enc.script'
$fC43 = Join-Path $GameDir 'gamedata\scripts\coop_actor.script'
$n = @'
-- COOP: M75a (edit 43). One story, one encyclopedia: the articles of the PDA "Encyclopedia" tab are SHARED by the whole group.
-- The HOST carries the story (manifest M81). Whatever article opens for anybody (host or client, any source) opens for everybody:
--   * the host runs the real Cord code (so the story consequences of a document run once, on the host) and watches its own player
--     for the info portions that open articles (the list is read from the Cord config, so a new article of the mod is shared too);
--   * a client does not run Cord code: it only tells the host WHAT was picked up (encfound), the host runs Cord code for it;
--   * every new info portion is broadcast to all clients (encinfo, "d" = news for the players, "s" = silent full sync);
--   * the host keeps the group set in memory (known). A new or respawned player is empty: the host gives its own player the set back,
--     a client asks the host for the full set (encreq) and gives itself the set back.
-- Not solved yet: the set lives only as long as the game session (no saves in coop, manifest 1.17 hole 1).
-- Edit 44 (M75b) adds to this module what else the group has to share: a message for chosen players only (tipto), "a stash was found" for the finders and the players near them,
-- the mark of the legendary stash (legend), the stash rewards of the PDA games for a client (puzrew/puzack), the notes of the photographer for a client (claim_for_client).
local CONFIG_INI    = "plugins\\lz_new_mechanics_encyclopedia.ltx"
local POLL_MS       = 1500   -- how often a machine looks at its own player
local HEAL_PER_TICK = 25     -- info portions given back per look (a respawned player is empty; do not flood the net)
local CHUNK_CHARS   = 2800   -- one host -> clients message (the channel drops messages over ~7000 chars)
local FULL_GAP_MS   = 2000   -- the host answers the requests for the full set at most this often
local REQ_RETRY_MS  = 5000
local REQ_MAX       = 6
local FLAGS = {
    { pattern = "^lz_ghost_city_note_%d+_found$",   flag = "lz_ghost_city_first_article_notified",   news = "lz_ghost_city_first_article_news" },
    { pattern = "^lz_pripyat_city_note_%d+_found$", flag = "lz_pripyat_city_first_article_notified", news = "lz_pripyat_city_first_article_news" }
}

local cand_list, cand_set = nil, nil  -- the info portions that open articles (from the Cord config)
local known, known_list = {}, {}      -- the group set (host: the truth; client: the mirror)
local news_wait = {}                  -- client: new for the group, the news is not shown yet
local last_poll, last_full, full_due = 0, -100000, false
local synced, req_tries, req_next = false, 0, 0
local first_item_logged = false
local fail_logged, err_logged = {}, {}

local function nlog(msg)
    pcall(function()
        local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
        if f then f:write(tostring(msg) .. "\n") f:close() end
    end)
end

local function log_once(key, msg)
    if err_logged[key] then return end
    err_logged[key] = true
    nlog("[coop-enc] " .. tostring(msg))
end

local function is_host()
    return alife() ~= nil
end

local function load_candidates()
    if cand_list then return end
    local list, set = {}, {}
    local function add(value)
        value = string.gsub(value or "", "^%s*(.-)%s*$", "%1")
        if value ~= "" and not set[value] then
            set[value] = true
            list[#list + 1] = value
        end
    end
    local ok, err = pcall(function()
        local ini = ini_file(CONFIG_INI)
        if ini:section_exist("encyclopedia_unlocks") then
            for i = 0, ini:line_count("encyclopedia_unlocks") - 1 do
                local _, _, value = ini:r_line("encyclopedia_unlocks", i, "", "")
                add(value)
            end
        end
        if ini:section_exist("encyclopedia_item_unlocks") then
            for i = 0, ini:line_count("encyclopedia_item_unlocks") - 1 do
                local _, _, value = ini:r_line("encyclopedia_item_unlocks", i, "", "")
                for part in string.gmatch(value or "", "[^,]+") do add(part) end
            end
        end
    end)
    cand_list, cand_set = list, set
    if not ok then log_once("cand", "cannot read " .. CONFIG_INI .. ": " .. tostring(err)) end
    nlog("[coop-enc] shared article list: " .. tostring(#list) .. " info portions, host=" .. tostring(is_host()))
end

local function has(info)
    local result = false
    pcall(function() result = db.actor:has_info(info) == true end)
    return result
end

local function give(info)
    if not db.actor then return false end
    pcall(function() db.actor:give_info_portion(info) end)
    local ok = has(info)
    if not ok and not fail_logged[info] then
        fail_logged[info] = true
        nlog("[coop-enc] the info portion did not stick: " .. tostring(info))
    end
    return ok
end

local function add_known(info)
    if known[info] then return false end
    known[info] = true
    known_list[#known_list + 1] = info
    return true
end

local function refresh_ui(mechanics)
    pcall(function()
        if ui_lz_encyclopedia_tab and ui_lz_encyclopedia_tab.refresh_if_created then ui_lz_encyclopedia_tab.refresh_if_created() end
    end)
    if mechanics then
        pcall(function()
            if lz_new_mechanics_pda and lz_new_mechanics_pda.refresh_encyclopedia_marker then lz_new_mechanics_pda.refresh_encyclopedia_marker(true) end
        end)
    end
end

-- the first article of a lore family brings a news and a flag in solo: do the same on this machine (quiet = only the flag)
local function lore_flag(info, quiet)
    for _, rule in ipairs(FLAGS) do
        if string.find(info, rule.pattern) and not has(rule.flag) then
            give(rule.flag)
            if not quiet then
                pcall(function() news_manager.send_tip(db.actor, rule.news, nil, nil, nil, nil) end)
            end
        end
    end
end

-- what the player of this machine sees when an article of somebody else opens (the host sees the news from the Cord code itself)
local function announce(info)
    if string.find(info, "^pf_story_doc_%d+_found$") then
        pcall(function() news_manager.send_tip(db.actor, "pf_story_document_unlocked", nil, nil, nil, nil) end)
    elseif string.find(info, "^lz_nm_encyclopedia_.*_found$") then
        pcall(function() xr_logic.pstor_store(db.actor, "lz_nm_encyclopedia_unread", true) end)
    elseif string.find(info, "^pf_photographer_%d+_found$") then
        pcall(function() news_manager.send_tip(db.actor, "pf_photographer_note_found", nil, nil, nil, nil) end)
    else
        lore_flag(info, false)
    end
end

-- give the player of THIS machine what the group knows; news only for the infos that are new for the group
local function apply_known()
    if not db.actor then return end
    local given, mechanics, told = 0, false, 0 -- COOP: corpse1b (told = news shown for an info the engine had already delivered)
    for _, info in ipairs(known_list) do
        if given >= HEAL_PER_TICK then break end
        if has(info) then
            -- COOP: corpse1b -- the engine (worldinfo1) has already put the info into this player's registry: the news of the group is still due
            if news_wait[info] then
                news_wait[info] = nil
                announce(info)
                told = told + 1
                if string.find(info, "^lz_nm_encyclopedia_") then mechanics = true end
            end
        elseif give(info) then
            given = given + 1
            if news_wait[info] then
                news_wait[info] = nil
                announce(info)
            else
                lore_flag(info, true)
            end
            if string.find(info, "^lz_nm_encyclopedia_") then mechanics = true end
        end
    end
    if given > 0 or told > 0 then refresh_ui(mechanics) end -- COOP: corpse1b
end

-- ---------------------------------------------------------------- edit 44 (M75b): messages for chosen players, the mark of the legendary stash, stash rewards of the PDA games, notes of the photographer
local NEAR_FINDER_SQR = 15 * 15  -- a stash was found: the players within this distance of a finder see the message too
local LEGEND_SPOT     = "pf_stash_orange"
local LEGEND_HINT     = "pf_story_legendary_stash_name"
local LEGEND_LEVEL    = "pripyat_full"
local LEGEND_FULL_MS  = 20000   -- the host repeats the state of the legendary stash this often (a late client, a lost packet)
local PUZ_FAST_TRIES  = 10      -- a stash reward of a PDA game is asked for every 3 s, after this many tries every 15 s (without end)
local TIERS = { green = true, cyan = true, purple = true, orange = true, red = true }

local legend, legend_sent, legend_full_at = nil, nil, 0  -- host: the legendary stash {id, x, y, z, eye}, what the clients were told last
local lg_client = nil                                    -- client: the mark of the legendary stash on my map {payload, kind, spot, obj}
local claim_ctx = nil                                    -- host: id of the item of a client whose note the Cord code looks at right now
local puz_pending, puz_order, puz_next = {}, {}, 0       -- client: stash rewards of PDA games that the host has not confirmed yet
local id_logged = false

local function my_id()
    local id = nil
    pcall(function() id = db.actor:id() end)
    return id
end

local function show_tip(text)
    pcall(function() news_manager.send_tip(db.actor, text, nil, "pf_stash", nil, nil) end)
end

local function log_my_id()
    if id_logged or not db.actor then return end
    id_logged = true
    nlog("[coop-enc] id of my player: " .. tostring(my_id()) .. ", host=" .. tostring(is_host()))
end

-- the PDA games look for the stash manager with rawget(_G, ...): the script must be loaded on this machine already (a plain global read loads it)
local touched = false
local function touch_stash_manager()
    if touched then return end
    touched = true
    pcall(function() local manager = pf_dynamic_stashes end)
end

-- host: a message for the listed players only (object ids of the players). Everybody gets the packet, a client shows it when its own id is in the list.
function tip_to(ids, text)
    local me = my_id()
    local parts = {}
    for _, id in ipairs(ids) do
        parts[#parts + 1] = tostring(id)
        if id == me then show_tip(text) end
    end
    pcall(function() coop_net.send("tipto", table.concat(parts, ".") .. ":" .. text) end)
end

local function on_tipto(payload)
    if is_host() then return end
    local list, text = string.match(payload or "", "^([%d%.]*):(.+)$")
    local me = my_id()
    if not text or not me then return end
    for id in string.gmatch(list, "%d+") do
        if tonumber(id) == me then show_tip(text) return end
    end
end

-- host: "a stash was found". points = {{x, y, z, radius squared}, ...} of the stashes found just now. The message goes to the finders (the players within
-- the discovery radius of a point) and to the players within 15 m of a finder. false = could not tell who found it (the caller shows it to everybody, as before).
function discovery_tip(message, points)
    if not is_host() or type(points) ~= "table" or #points == 0 then return false end
    local players = {}
    pcall(function()
        for _, o in pairs(coop_actor.players()) do
            local alive = true
            pcall(function() alive = o:alive() end)
            if alive then players[#players + 1] = { id = o:id(), pos = o:position() } end
        end
    end)
    if #players == 0 then return false end
    local finder = {}
    local any = false
    for i, pl in ipairs(players) do
        for _, pt in ipairs(points) do
            local r2 = pt[4] or 100
            r2 = r2 + 2 * math.sqrt(r2) + 1  -- a player may have moved a little since the check
            local dx, dy, dz = pl.pos.x - pt[1], pl.pos.y - pt[2], pl.pos.z - pt[3]
            if dx * dx + dy * dy + dz * dz <= r2 then finder[i] = true any = true break end
        end
    end
    if not any then return false end
    local ids = {}
    for i, pl in ipairs(players) do
        local show = finder[i] == true
        if not show then
            for j, other in ipairs(players) do
                if finder[j] then
                    local dx, dy, dz = pl.pos.x - other.pos.x, pl.pos.y - other.pos.y, pl.pos.z - other.pos.z
                    if dx * dx + dy * dy + dz * dz <= NEAR_FINDER_SQR then show = true break end
                end
            end
        end
        if show then ids[#ids + 1] = pl.id end
    end
    log_once("disc", "stash found: the message goes to the players " .. table.concat(ids, ",") .. " of " .. tostring(#players) .. " (further finds are not logged)")
    tip_to(ids, message)
    return true
end

-- ---- the legendary stash (the story, one for the world): the host tells the clients where it is, a client puts a mark on its own map
local function legend_text()
    if not legend then return "-" end
    return string.format("%d,%.2f,%.2f,%.2f,%d", legend.id, legend.x, legend.y, legend.z, legend.eye)
end

local function legend_push(force)
    local text = legend_text()
    if not force and text == legend_sent then return end
    legend_sent = text
    pcall(function() coop_net.send("legend", text) end)
end

-- host: called by the Cord code of the legendary stash (pf_story_encounter.script) when its mark is set or removed (pos = nil: removed)
function legend_mark(box_id, pos, taken)
    if not is_host() then return end
    if pos == nil then
        legend = nil
    else
        legend = { id = tonumber(box_id) or 0, x = pos[1], y = pos[2], z = pos[3], eye = taken and 1 or 0 }
    end
    legend_push(false)
end

local function legend_clear()
    local g = lg_client
    lg_client = nil
    if not g then return end
    pcall(function()
        if g.spot and level.map_remove_user_spot then level.map_remove_user_spot(g.kind, g.spot) end
        if g.obj then
            local n = 0
            while n < 16 and level.map_has_object_spot(g.obj, g.kind) ~= 0 do
                level.map_remove_object_spot(g.obj, g.kind)
                n = n + 1
            end
        end
    end)
end

local function legend_alive(g)
    local alive = false
    pcall(function()
        if g.spot then
            local v = level.map_has_user_spot(g.kind, g.spot)
            alive = (v == true) or (type(v) == "number" and v ~= 0)
        elseif g.obj then
            alive = level.map_has_object_spot(g.obj, g.kind) ~= 0
        end
    end)
    return alive
end

local function on_legend(payload)
    if is_host() then return end
    local ok, err = pcall(function()
        if payload == nil or payload == "" or payload == "-" then
            legend_clear()
            return
        end
        local id, x, y, z, eye = string.match(payload, "^(%d+),([%-%d%.]+),([%-%d%.]+),([%-%d%.]+),(%d)$")
        if not id then return end
        if lg_client and lg_client.payload == payload and legend_alive(lg_client) then return end
        legend_clear()
        local kind = LEGEND_SPOT .. (eye == "1" and "_eye" or "")
        local rec = { payload = payload, kind = kind }
        -- by the COORDINATES (a mark of an object works only while the object is online on this machine); an old engine has no such call
        if level.map_add_user_spot and level.map_remove_user_spot and level.map_has_user_spot then
            local spot = level.map_add_user_spot(kind, LEGEND_LEVEL, tonumber(x), tonumber(y), tonumber(z), LEGEND_HINT)
            if spot and spot ~= 65535 then rec.spot = spot end
        end
        if not rec.spot then
            rec.obj = tonumber(id)
            level.map_add_object_spot_ser(rec.obj, kind, LEGEND_HINT)
        end
        lg_client = rec
        nlog("[coop-enc] mark of the legendary stash: " .. kind .. " (" .. (rec.spot and "by coordinates" or "by object") .. ")")
    end)
    if not ok then log_once("legend", "mark of the legendary stash failed: " .. tostring(err)) end
end

-- ---- stash rewards of the PDA games (tab "Applications"): the solo code needs the stash manager (the host). A client asks the host, the host gives the stash.
-- Called instead of the Cord functions of pf_dynamic_stashes.script on a client (they need A-Life):
function puzzle_queue(reward_id, tier)
    reward_id = string.lower(tostring(reward_id or ""))
    tier = string.lower(tostring(tier or ""))
    if reward_id == "" or not TIERS[tier] then return false, "invalid_reward" end
    if not puz_pending[reward_id] then
        puz_pending[reward_id] = { tier = tier, tries = 0 }
        puz_order[#puz_order + 1] = reward_id
        puz_next = 0
        nlog("[coop-enc] a stash reward (" .. tier .. ") of a PDA game is asked from the host")
    end
    return true, "queued"
end

function puzzle_deliver(silent)
    return true, "sent_to_host"  -- the delivery is repeated by this module until the host confirms
end

local function puzzle_resend(now)
    if #puz_order == 0 or now < puz_next then return end
    local fast = false
    for _, id in ipairs(puz_order) do
        local r = puz_pending[id]
        r.tries = r.tries + 1
        if r.tries < PUZ_FAST_TRIES then fast = true end
        pcall(function() coop_net.send_host("puzrew", id .. "," .. r.tier) end)
    end
    puz_next = now + (fast and 3000 or 15000)
end

local function on_puzack(payload)
    if is_host() then return end
    local who, id, ok = string.match(payload or "", "^(%d+),([%w_%-]+),(%d)$")
    if not who then return end
    local me = my_id()
    if me and tonumber(who) ~= me then return end
    if ok ~= "1" or not puz_pending[id] then return end
    puz_pending[id] = nil
    for i, v in ipairs(puz_order) do
        if v == id then table.remove(puz_order, i) break end
    end
    nlog("[coop-enc] the host confirmed a stash reward of a PDA game")
end

-- host: a client asks for the stash of a won PDA game; the stash is the one of the world (everybody sees the mark), the message is for the winner
local function host_puzzle_reward(actor_id, payload)
    local id, tier = string.match(payload or "", "^([%w_%-]+),(%a+)$")
    if not id or not TIERS[tier] then return end
    local ok, granted, detail = pcall(function() return pf_dynamic_stashes.grant_puzzle_reward_once(id, tier, nil, true) end)
    local done = ok and granted == true
    if not ok then
        log_once("puzerr", "the stash reward of a PDA game failed: " .. tostring(granted))
    elseif not done then
        log_once("puz_" .. tostring(detail), "the stash reward of a PDA game was not given: " .. tostring(detail))
    end
    if done and detail == "granted" then
        nlog("[coop-enc] a stash (" .. tier .. ") for the player " .. tostring(actor_id) .. " for a PDA game")
        local pid = tonumber(actor_id)
        if pid then tip_to({ pid }, "pf_puzzle_stash_reward_" .. tier) end
    end
    pcall(function() coop_net.send("puzack", tostring(actor_id) .. "," .. id .. "," .. (done and "1" or "0")) end)
end

-- host: the Cord code of the notes of the photographer asks "is this note one of a client that is being claimed now?"
function claim_for_client(index, id)
    return claim_ctx ~= nil and id ~= nil and claim_ctx == id
end

-- ---------------------------------------------------------------- host
local function broadcast(mode, list)
    local buf, len, sent = {}, 0, 0
    local function flush()
        local payload = mode .. "," .. table.concat(buf, ",")
        pcall(function() coop_net.send("encinfo", payload) end)
        sent = sent + 1
        buf, len = {}, 0
    end
    for _, info in ipairs(list) do
        if len + #info + 1 > CHUNK_CHARS and #buf > 0 then flush() end
        buf[#buf + 1] = info
        len = len + #info + 1
    end
    if #buf > 0 or sent == 0 then flush() end
end

-- the real Cord handlers, as the solo hero does it (bind_stalker.actor_binder:on_item_take): mechanics items, lore notes, story documents
local function host_run_cord(item)
    local unlocked = 0
    local ok, err = pcall(function() unlocked = lz_nm_world.actor_on_mechanics_item_take(item) or 0 end)
    if not ok then log_once("mech", "mechanics take error: " .. tostring(err)) end
    if unlocked > 0 then refresh_ui(true) end
    ok, err = pcall(function() lz_new_mechanics.actor_on_lore_item_take(item) end)
    if not ok then log_once("lore", "lore take error: " .. tostring(err)) end
end

-- ---------------------------------------------------------------- edit 45 (M75c): the marks of the stashes by COORDINATES for the clients
-- The channel "stash" (coop_net.script) puts a mark on an OBJECT (a box id). A client has that object only while it is online on its machine, so a stash far away
-- (the hint of a blue/purple stash, the reward of a PDA game) had no mark on the client. The host sends the coordinates too (channel "spos"), a client puts a mark on the
-- coordinates for every stash whose box is not online on it. One stash: "<box id>,<tier letter>,<eye 0/1>,<x>,<y>,<z>;" (the host: pf_dynamic_stashes.coop_stash_marks)
local SPOS_CHUNK    = 5500    -- characters of stashes in one message (a message may have about 7000)
local SPOS_CHECK_MS = 1000    -- the host looks at the list of stashes this often
local SPOS_FULL_MS  = 20000   -- ... and repeats the whole list this often (a late client, a lost packet)
local SPOS_APPLY_MS = 2000    -- the client looks again at its marks this often (a box that got online, a mark that was lost)
local SPOS_KIND = { g = "pf_stash_green", c = "pf_stash_cyan", p = "pf_stash_purple", o = "pf_stash_orange", r = "pf_stash_red" }
local SPOS_HINT = "pf_dynamic_stash_name"

local spos_sent, spos_gen, spos_check_at, spos_full_at = nil, 0, 0, 0   -- host: the last list, the number of the message, the timers
local spos_in = { gen = nil, parts = {}, got = 0, total = 0 }            -- client: the message that is being put together
local spos_list = {}       -- client: the last complete list { {id, t, eye, x, y, z}, ... }
local spos_shown = {}      -- client: box id -> { kind, spot } (the marks on coordinates that this module has put)
local spos_apply_at = 0
local spos_logged = nil

local function spos_push(now)
    if not is_host() or now < spos_check_at then return end
    spos_check_at = now + SPOS_CHECK_MS
    local ok, list = pcall(function() return pf_dynamic_stashes.coop_stash_marks() end)
    if not ok or type(list) ~= "table" then
        if not ok then log_once("spos_host", "list of the stashes failed: " .. tostring(list)) end
        return
    end
    local text = table.concat(list)
    if text == spos_sent and now < spos_full_at then return end
    spos_sent = text
    spos_full_at = now + SPOS_FULL_MS
    spos_gen = spos_gen + 1
    local chunks, buf, len = {}, {}, 0
    for i = 1, #list do
        if len + #list[i] > SPOS_CHUNK and #buf > 0 then
            chunks[#chunks + 1] = table.concat(buf)
            buf, len = {}, 0
        end
        buf[#buf + 1] = list[i]
        len = len + #list[i]
    end
    chunks[#chunks + 1] = table.concat(buf)
    for i = 1, #chunks do
        pcall(function() coop_net.send("spos", string.format("%d,%d,%d|%s", spos_gen, i, #chunks, chunks[i])) end)
    end
end

local function spos_remove(id)
    local rec = spos_shown[id]
    spos_shown[id] = nil
    if rec and rec.spot then
        pcall(function() level.map_remove_user_spot(rec.kind, rec.spot) end)
    end
end

local function spos_alive(rec)
    local alive = false
    pcall(function()
        local v = level.map_has_user_spot(rec.kind, rec.spot)
        alive = (v == true) or (type(v) == "number" and v ~= 0)
    end)
    return alive
end

local function spos_apply()
    if is_host() then return end
    if not (level.map_add_user_spot and level.map_remove_user_spot and level.map_has_user_spot) then return end
    local want, n_pos, n_obj = {}, 0, 0
    for _, s in ipairs(spos_list) do
        want[s.id] = true
        local online = false
        pcall(function() online = level.object_by_id(s.id) ~= nil end)
        if online then
            n_obj = n_obj + 1
            if spos_shown[s.id] then spos_remove(s.id) end  -- the mark on the object (coop_net.script) shows this stash now
        else
            local kind = SPOS_KIND[s.t]
            if kind then
                if s.eye then kind = kind .. "_eye" end
                local rec = spos_shown[s.id]
                if rec and (rec.kind ~= kind or not spos_alive(rec)) then
                    spos_remove(s.id)
                    rec = nil
                end
                if not rec then
                    local ok, spot = pcall(function() return level.map_add_user_spot(kind, LEGEND_LEVEL, s.x, s.y, s.z, SPOS_HINT) end)
                    if ok and spot and spot ~= 65535 then spos_shown[s.id] = { kind = kind, spot = spot } end
                end
                if spos_shown[s.id] then n_pos = n_pos + 1 end
            end
        end
    end
    for id in pairs(spos_shown) do
        if not want[id] then spos_remove(id) end
    end
    local summary = tostring(n_pos) .. "/" .. tostring(n_obj) .. "/" .. tostring(#spos_list)
    if summary ~= spos_logged then
        spos_logged = summary
        nlog("[coop-enc] stash marks on my map: by coordinates " .. tostring(n_pos) .. ", by object " .. tostring(n_obj) .. ", of " .. tostring(#spos_list))
    end
end

local function on_spos(payload)
    if is_host() then return end
    local gen, idx, total, rest = string.match(payload or "", "^(%d+),(%d+),(%d+)|(.*)$")
    if not gen then return end
    gen, idx, total = tonumber(gen), tonumber(idx), tonumber(total)
    if spos_in.gen ~= gen then spos_in = { gen = gen, parts = {}, got = 0, total = total } end
    if not spos_in.parts[idx] then
        spos_in.parts[idx] = rest
        spos_in.got = spos_in.got + 1
    end
    if spos_in.got < spos_in.total then return end
    local list = {}
    for i = 1, spos_in.total do
        for id, t, eye, x, y, z in string.gmatch(spos_in.parts[i] or "", "(%d+),(%a),(%d),(%-?%d+),(%-?%d+),(%-?%d+);") do
            list[#list + 1] = { id = tonumber(id), t = t, eye = (eye == "1"), x = tonumber(x), y = tonumber(y), z = tonumber(z) }
        end
    end
    spos_in = { gen = nil, parts = {}, got = 0, total = 0 }
    spos_list = list
    spos_apply_at = time_global() + SPOS_APPLY_MS
    local ok, err = pcall(spos_apply)
    if not ok then log_once("spos_cl", "marks on coordinates failed: " .. tostring(err)) end
end

-- the notes of the photographer taken by the HOST player: in solo the hero binder calls the Cord code (pf_photographer_notes.claim), in coop nobody does.
-- At the moment of the callback the item may not be a child of the player yet: the claim is repeated for a few seconds.
local photo_wait = {}
local function photo_try(id, rec)
    rec.tries = rec.tries + 1
    local stand = { id = function() return id end, section = function() return rec.sec end }
    local pok, perr = pcall(function() pf_photographer_notes.claim(stand) end)
    if not pok then log_once("photo_host", "photographer note error: " .. tostring(perr)) end
    local index = tonumber(string.match(rec.sec, "(%d%d)$"))
    return index ~= nil and has(string.format("pf_photographer_%02d_found", index))
end

local function host_photographer(obj)
    local sec = obj:section()
    if type(sec) ~= "string" or not string.find(sec, "^pf_photographer_note_%d%d$") then return end
    local id = obj:id()
    if photo_wait[id] then return end
    local rec = { sec = sec, tries = 0 }
    if not photo_try(id, rec) then photo_wait[id] = rec end
end

local function photo_retry()
    for id, rec in pairs(photo_wait) do
        if photo_try(id, rec) or rec.tries >= 6 then photo_wait[id] = nil end
    end
end

local function host_poll(now)
    if not db.actor then return end
    log_my_id()
    photo_retry()
    spos_push(now) -- COOP: edit 45
    load_candidates()
    local fresh = {}
    for _, info in ipairs(cand_list) do
        if not known[info] and has(info) then
            add_known(info)
            fresh[#fresh + 1] = info
        end
    end
    if #fresh > 0 then
        nlog("[coop-enc] new for the group: " .. table.concat(fresh, " "))
        broadcast("d", fresh)
        refresh_ui(false)
    end
    -- the player of the host may be a new one (respawn): give back what the group knows
    local given = 0
    for _, info in ipairs(known_list) do
        if given >= HEAL_PER_TICK then break end
        if not has(info) then
            if give(info) then lore_flag(info, true) end
            given = given + 1
        end
    end
    legend_push(false)
    if full_due and now - last_full >= FULL_GAP_MS then
        full_due = false
        last_full = now
        broadcast("s", known_list)
        legend_push(true)
    end
    if now >= legend_full_at then
        legend_full_at = now + LEGEND_FULL_MS
        legend_push(true)
    end
end

-- a client reports a pickup: the item is not in the inventory of the host, so the Cord code gets a stand-in with the same id and section
local function host_found_by_client(actor_id, payload)
    local sec, id = string.match(payload or "", "^([%w_]+),(%d+)$")
    if not sec then return end
    local item_id = tonumber(id)
    local stand_in = {
        id = function() return item_id end,
        section = function() return sec end
    }
    nlog("[coop-enc] a client (" .. tostring(actor_id) .. ") picked up " .. sec)
    host_run_cord(stand_in)
    if string.find(sec, "^pf_photographer_note_%d%d$") then
        -- the Cord code takes a note only from the inventory of the host: claim_for_client() lets it take the note of this client
        claim_ctx = item_id
        local pok, perr = pcall(function() pf_photographer_notes.claim(stand_in) end)
        claim_ctx = nil
        if not pok then log_once("photo", "photographer note error: " .. tostring(perr)) end
    end
    host_poll(time_global())
end

local function host_wants_full(actor_id, payload)
    full_due = true
end

-- ---------------------------------------------------------------- client
local function client_tick(now)
    log_my_id()
    touch_stash_manager()
    puzzle_resend(now)
    if now >= spos_apply_at then -- COOP: edit 45
        spos_apply_at = now + SPOS_APPLY_MS
        local ok, err = pcall(spos_apply)
        if not ok then log_once("spos_cl", "marks on coordinates failed: " .. tostring(err)) end
    end
    if not synced and req_tries < REQ_MAX and now >= req_next then
        req_tries = req_tries + 1
        req_next = now + REQ_RETRY_MS
        pcall(function() coop_net.send_host("encreq", "") end)
    end
    apply_known()
end

local function on_encinfo(payload)
    if is_host() then return end
    load_candidates()
    local mode, rest = string.match(payload or "", "^(%a),(.*)$")
    if not mode then return end
    if mode == "s" then synced = true end
    local added = 0
    for info in string.gmatch(rest, "[^,]+") do
        if cand_set[info] and add_known(info) then
            added = added + 1
            if mode == "d" then news_wait[info] = true end
        end
    end
    if added > 0 then
        nlog("[coop-enc] the group set grew by " .. tostring(added) .. " (mode " .. mode .. "), now " .. tostring(#known_list))
        apply_known()
    end
end

-- which items are worth a message to the host (a client picks up ammo and food all the time)
local function relevant_section(sec)
    if type(sec) ~= "string" then return false end
    if string.find(sec, "^pf_story_document_%d%d$") then return true end
    if string.find(sec, "^pf_photographer_note_%d%d$") then return true end
    local result = false
    pcall(function()
        if lz_nm_world.ghost_city_note_index(sec) or lz_nm_world.pripyat_city_note_index(sec) then
            result = true
            return
        end
        local canon = core.canonical_item_section(sec) or sec
        local ini = ini_file(CONFIG_INI)
        if ini:line_exist("encyclopedia_item_unlocks", canon) then result = true end
    end)
    return result
end

-- ---------------------------------------------------------------- called from coop_actor.script
-- the local player picked up an item (callback.on_item_take, set in become_local)
function on_item_take(obj)
    if not obj then return end
    if not first_item_logged then
        first_item_logged = true
        nlog("[coop-enc] item-take callback is active (first item: " .. tostring(obj:section()) .. "), host=" .. tostring(is_host()))
    end
    if is_host() then
        host_run_cord(obj)
        host_photographer(obj)
        host_poll(time_global())
    else
        local sec = obj:section()
        if relevant_section(sec) then
            pcall(function() coop_net.send_host("encfound", sec .. "," .. tostring(obj:id())) end)
        end
    end
end

-- a local player (new or respawned) is bound on this machine
function on_local_actor()
    last_poll = 0
    synced, req_tries, req_next = false, 0, 0
    nlog("[coop-enc] local player bound, host=" .. tostring(is_host()) .. ", group set " .. tostring(#known_list))
end

-- every frame of the local player; the work is throttled here
function tick()
    local now = time_global()
    if now - last_poll < POLL_MS then return end
    last_poll = now
    if not db.actor then return end
    load_candidates()
    if is_host() then host_poll(now) else client_tick(now) end
end

coop_net.register("encinfo", on_encinfo)
coop_net.register_client("encfound", host_found_by_client)
coop_net.register_client("encreq", host_wants_full)
coop_net.register("tipto", on_tipto)
coop_net.register("legend", on_legend)
coop_net.register("spos", on_spos)
coop_net.register("puzack", on_puzack)
coop_net.register_client("puzrew", host_puzzle_reward)
'@
$n = $n.Replace("`r`n", "`n") + "`n"
Plan-NewFile $fE43 'coop_enc.script (the shared encyclopedia of the group)' $n
$o = @'
    pcall(coop_init_class_tables) -- COOP: client class tables
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    pcall(coop_init_class_tables) -- COOP: client class tables
    -- COOP: M75a (edit 43). The solo hero binder owns the "item taken" callback, the mp actor had none, so encyclopedia articles never opened in coop. The local player of EVERY machine reports its pickups to coop_enc.script (the encyclopedia is shared by the group).
    pcall(function() self.object:set_callback(callback.on_item_take, self.coop_item_take, self) end)
    pcall(function() coop_enc.on_local_actor() end)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralPackFile $fC43 'coop_actor.script (item take callback and the shared encyclopedia of the local player)' 'callback.on_item_take, self.coop_item_take' $o $n
$o = @'
function coop_actor_binder:coop_box_take_client(box, item)
    pcall(function() coop_net.send_host("boxtake", box:id() .. "," .. item:id()) end)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function coop_actor_binder:coop_box_take_client(box, item)
    pcall(function() coop_net.send_host("boxtake", box:id() .. "," .. item:id()) end)
end

-- COOP: M75a (edit 43). Only the ENCYCLOPEDIA part of the solo handler (bind_stalker.actor_binder:on_item_take): the host runs the Cord code, a client tells the host what it picked up (coop_enc.script). Stashes, trade, artefacts, equipment are not wired yet.
function coop_actor_binder:coop_item_take(obj, previous_owner_id)
    if not obj then return end
    local ok, err = pcall(function() coop_enc.on_item_take(obj) end)
    if not ok and not self.enc_err then self.enc_err = true; coop_log("[coop-enc] item take error: " .. tostring(err)) end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralPackFile $fC43 'coop_actor.script (handler of the item take)' 'function coop_actor_binder:coop_item_take' $o $n
$o = @'
    coop_client_surge_tick() -- COOP: surge effects on the client (3a)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    coop_client_surge_tick() -- COOP: surge effects on the client (3a)
    local eok, eerr = pcall(function() coop_enc.tick() end) -- COOP: M75a (edit 43), the shared encyclopedia (work is throttled inside)
    if not eok and not self.enc_tick_err then self.enc_tick_err = true; coop_log("[coop-enc] tick error: " .. tostring(eerr)) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralPackFile $fC43 'coop_actor.script (every frame of the shared encyclopedia, throttled inside)' 'coop_enc.tick()' $o $n


# Edit 44 (M75b): what else the group shares. (1) coop_enc.script (replaced, it is ours): the message "a stash was found" only for the finders and the players within 15 m, the mark of the legendary stash for the clients,
#     the stash rewards of the PDA games (tab Applications) for a client (the host gives the stash), the notes of the photographer for a client, news of the story for every player.
# (2) Cord scripts: pf_dynamic_stashes.script (the message of a find, rewards of the PDA games, news of the archive stash), pf_story_encounter.script (mark and news of the legendary stash),
#     pf_photographer_notes.script (a note of a client). Every edit is marked // COOP: edit 44. Markers are short texts that exist only after the edit.
$files44s = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$files44e = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_story_encounter.script'),(Join-Path $GameDir 'gamedata\scripts\pf_story_encounter.script'))
$files44p = @((Join-Path $GameDir 'ixr_addons\~pf-photo-story\scripts\pf_photographer_notes.script'))
$o = @'
-- COOP: replicate the discovered-stash map marks to the clients (host only; channel: coop_net.script).
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: edit 44 (M75b). WHO found a stash: the points of the stashes found just now are collected, coop_enc.discovery_tip() shows the message "something interesting here"
-- to the finders (players within the discovery radius) and to the players within 15 m of a finder, not to a player who is far away (it baited him to a stash that is not there).
function impl.coop_note_found(slot)
	pcall(function()
		local tier = tier_data[slot.tier]
		local p = slot.point and slot.point.position
		if not tier or not p then return end
		local list = impl.coop_found
		if not list then list = {} impl.coop_found = list end
		list[#list + 1] = { p[1], p[2], p[3], tier.discovery_distance_sqr }
	end)
end

function impl.coop_discovery_message()
	local list = impl.coop_found
	impl.coop_found = nil
	local handled = false
	pcall(function() handled = coop_enc.discovery_tip(DISCOVERY_MESSAGE, list) == true end)
	if not handled then -- the old way: everybody (nobody could be named as the finder)
		news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", DISCOVERY_MESSAGE)
	end
end

-- COOP: replicate the discovered-stash map marks to the clients (host only; channel: coop_net.script).
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44s 'pf_dynamic_stashes.script: who found a stash (functions)' 'function impl.coop_note_found' $o $n
$o = @'
		if slot.state.discovered and not was_discovered then discovered_any = true end
	end
	if discovered_any then
		news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", DISCOVERY_MESSAGE) -- COOP: clients too
	end
	return actor_position
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if slot.state.discovered and not was_discovered then
			discovered_any = true
			impl.coop_note_found(slot) -- COOP: edit 44, who found it (marker loop)
		end
	end
	if discovered_any then
		impl.coop_discovery_message() -- COOP: edit 44, the finders and the players near them (was: everybody)
	end
	return actor_position
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44s 'pf_dynamic_stashes.script: the message of a find (marker loop)' 'impl.coop_note_found(slot) -- COOP: edit 44, who found it (marker loop)' $o $n
$o = @'
		if is_discovered and not was_discovered then discovered_any = true end
	end
	if discovered_any then
		news_manager.send_tip(db.actor, DISCOVERY_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", DISCOVERY_MESSAGE) -- COOP: clients too
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if is_discovered and not was_discovered then
			discovered_any = true
			impl.coop_note_found(slot) -- COOP: edit 44, who found it (update)
		end
	end
	if discovered_any then
		impl.coop_discovery_message() -- COOP: edit 44, the finders and the players near them (was: everybody)
	end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44s 'pf_dynamic_stashes.script: the message of a find (update)' 'impl.coop_note_found(slot) -- COOP: edit 44, who found it (update)' $o $n
$o = @'
function queue_puzzle_reward_once(reward_id, tier)
	if not SYSTEM_ENABLED then return false, "system_disabled" end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function queue_puzzle_reward_once(reward_id, tier)
	-- COOP: edit 44 (M75b). A client has no A-Life and no stash manager: coop_enc.script asks the host, the host gives the stash (mark for everybody, message for the winner)
	if alife() == nil then return coop_enc.puzzle_queue(reward_id, tier) end
	if not SYSTEM_ENABLED then return false, "system_disabled" end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44s 'pf_dynamic_stashes.script: stash reward of a PDA game (queue)' 'return coop_enc.puzzle_queue(reward_id, tier)' $o $n
$o = @'
function deliver_pending_puzzle_rewards(silent)
	if not SYSTEM_ENABLED then return false, "system_disabled" end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function deliver_pending_puzzle_rewards(silent)
	if alife() == nil then return coop_enc.puzzle_deliver(silent) end -- COOP: edit 44, a client (the host gives the stash, see queue_puzzle_reward_once)
	if not SYSTEM_ENABLED then return false, "system_disabled" end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44s 'pf_dynamic_stashes.script: stash reward of a PDA game (deliver)' 'return coop_enc.puzzle_deliver(silent)' $o $n
$o = @'
		news_manager.send_tip(db.actor, "pf_story_archive_stash_revealed", nil, "pf_stash", nil, nil)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		news_manager.send_tip(db.actor, "pf_story_archive_stash_revealed", nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", "pf_story_archive_stash_revealed") -- COOP: edit 44, the story is shared: every player sees the news
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44s 'pf_dynamic_stashes.script: news of the archive stash for everybody' '"tip", "pf_story_archive_stash_revealed"' $o $n
$o = @'
local function remove_stash_marker(box_id)
	if not box_id then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function remove_stash_marker(box_id)
	if not box_id then return end
	pcall(function() coop_enc.legend_mark(nil) end) -- COOP: edit 44 (M75b), the clients remove their mark too
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44e 'pf_story_encounter.script: legendary stash mark removed (clients)' 'coop_enc.legend_mark(nil)' $o $n
$o = @'
			level.map_remove_object_spot(box.id, previous)
			attempts = attempts + 1
		end
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			level.map_remove_object_spot(box.id, previous)
			attempts = attempts + 1
		end
	end
	-- COOP: edit 44 (M75b). The legendary stash is the story, one for the world: the clients get a mark on their maps (by coordinates, coop_enc.script)
	pcall(function() coop_enc.legend_mark(box.id, STASH_POSITION, taken) end)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44e 'pf_story_encounter.script: legendary stash mark set (clients)' 'coop_enc.legend_mark(box.id, STASH_POSITION, taken)' $o $n
$o = @'
		news_manager.send_tip(db.actor, "pf_story_legendary_revealed_news", nil, nil, nil, nil)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		news_manager.send_tip(db.actor, "pf_story_legendary_revealed_news", nil, nil, nil, nil)
		pcall(coop_net.send, "tip", "pf_story_legendary_revealed_news") -- COOP: edit 44, the story is shared: every player sees the news
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44e 'pf_story_encounter.script: news of the legendary stash for everybody' '"tip", "pf_story_legendary_revealed_news"' $o $n
$o = @'
    local object=id and alife():object(id,true)
    if not object or object:section_name()~=section(index) or
        tonumber(object.parent_id)~=db.actor:id() then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local object=id and alife():object(id,true)
    -- COOP: edit 44 (M75b). The note that a CLIENT picked up is not in the inventory of the host: coop_enc.script says so while the host handles the report of that client
    local coop_ok=coop_enc and coop_enc.claim_for_client and coop_enc.claim_for_client(index,id)
    if not coop_ok and (not object or object:section_name()~=section(index) or
        tonumber(object.parent_id)~=db.actor:id()) then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files44p 'pf_photographer_notes.script: the note of a client' 'coop_enc.claim_for_client(index,id)' $o $n


# Edit 45 (M75c): the marks of the stashes for the clients by COORDINATES. The old channel marks an OBJECT (a box id), a client has no such object when the stash is far away (the hint of a blue/purple stash,
#     the reward of a PDA game), so it saw no mark. (1) coop_enc.script (replaced, it is ours): the channel spos (host sends, a client draws the marks on the map by coordinates). (2) pf_dynamic_stashes.script:
#     one new function coop_stash_marks() (the list for the host; nothing else changed). The edit is marked // COOP: edit 45.
$files45 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$o = @'
function impl.marker_box(slot)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: edit 45 (M75c). The list of the discovered stashes WITH COORDINATES for coop_enc.script (channel "spos"): a client puts a mark on the coordinates when the box is not online
-- on its machine (a stash far away: the hint of a stash, the reward of a PDA game). The same conditions as coop_sync_markers. One stash: "<box id>,<tier letter>,<eye 0/1>,<x>,<y>,<z>;"
function coop_stash_marks()
	local list = {}
	for _, slot in ipairs(slots) do
		if #list < 450 and slot.id and slot.state and slot.state.discovered and not slot.state.depleted and tier_data[slot.tier] then
			local box = impl.marker_box(slot)
			if box then
				local p = box.position
				list[#list + 1] = string.format("%d,%s,%d,%d,%d,%d;", slot.id, string.sub(slot.tier, 1, 1),
					slot.state.item_taken == true and 1 or 0, math.floor(p.x + 0.5), math.floor(p.y + 0.5), math.floor(p.z + 0.5))
			end
		end
	end
	return list
end

function impl.marker_box(slot)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files45 'pf_dynamic_stashes.script: list of the stashes with coordinates for the clients (edit 45)' 'function coop_stash_marks' $o $n

# ---- Edit 46: pf_guardian_compass_buffs.script: game_object has no __eq in this engine, compare by id ----
# Before dev.138 the whole file came with the pack; since the addons were merged (dev.132) it is Cord's file in ixr_addons\zz_main, so it is patched like the others.
$files46 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_guardian_compass_buffs.script'))
$o = @'
-- Keeper's Compass: flat +8 recovery and +5% sprint while worn on the belt.
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: game_object has no __eq in this engine; compare by id
local function coop_same(a, b)
    if a == nil or b == nil then return a == nil and b == nil end
    return a:id() == b:id()
end

-- Keeper's Compass: flat +8 recovery and +5% sprint while worn on the belt.
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files46 'pf_guardian_compass_buffs.script: coop_same helper (edit 46)' 'local function coop_same(a, b)' $o $n
Plan-LiteralMulti $files46 'pf_guardian_compass_buffs.script: coop_same in restore_sprint (edit 46)' 'if actor and coop_same(actor, state.actor) and state.sprint_target then' 'if actor and actor == state.actor and state.sprint_target then' 'if actor and coop_same(actor, state.actor) and state.sprint_target then'
Plan-LiteralMulti $files46 'pf_guardian_compass_buffs.script: coop_same in update (edit 46)' 'if not coop_same(actor, state.actor) then' 'if actor ~= state.actor then' 'if not coop_same(actor, state.actor) then'
Plan-LiteralMulti $files46 'pf_guardian_compass_buffs.script: coop_same in is_active (edit 46)' 'return state.active and coop_same(state.actor, db.actor)' 'return state.active and state.actor == db.actor' 'return state.active and coop_same(state.actor, db.actor)'

# ---- Edit 47: surge_manager.script: get_nearest_cover must not fail before initialize() ----
# The folder name carries the version of the weather addon (v2.3 now): every folder ixray-paradox-weather-unit* is looked at. The first one must match, the others are patched only when they match.
$surgeDirs = @(Get-ChildItem -LiteralPath (Join-Path $GameDir 'ixr_addons') -Directory -Filter 'ixray-paradox-weather-unit*' -ErrorAction SilentlyContinue)
$files47 = @($surgeDirs | ForEach-Object { Join-Path $_.FullName 'scripts\surge_manager.script' })
if ($files47.Count -eq 0) { $files47 = @((Join-Path $GameDir 'ixr_addons\ixray-paradox-weather-unit-v2.3\scripts\surge_manager.script')) } # reported as MISSING
$o = @'
function CSurgeManager:get_nearest_cover()
	if self.loaded then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function CSurgeManager:get_nearest_cover()
	-- COOP: a restored surge task can ask before bind_stalker calls initialize() (covers/ini are nil then): no cover yet
	if self.covers == nil or self.ini == nil then return nil end
	if self.loaded then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files47 'surge_manager.script: get_nearest_cover guard (edit 47)' 'if self.covers == nil or self.ini == nil then return nil end' $o $n

# ---- Edit 48: Esc menu of the coop HOST: Save button. The engine (UIMMShniaga.cpp, savebtn1) takes the list menu_main_mm_host for the host, every other player keeps menu_main_mm;
#      the window itself (ui_coop_save.script) comes with the pack ----
Plan-Literal $xml1 'ui_mm_main.xml: Esc menu of the coop host (edit 48)' '<menu_main_mm_host ' `
    "</menu_main_mm>" `
    "</menu_main_mm>`n`n    <!-- COOP: Esc menu of the coop HOST (the engine takes it instead of menu_main_mm when OnServer(); the Save window is ui_coop_save.script) -->`n    <menu_main_mm_host btn_height=`"60`" font=`"ui_font_pf_fa_menu`" align=`"l`" a=`"255`" r=`"214`" g=`"210`" b=`"199`">`n        <btn name=`"btn_ret`" caption=`"pf_fa_return_game`"/>`n        <btn name=`"btn_coop_save`" caption=`"pf_fa_save_game`"/>`n        <btn name=`"btn_options`" caption=`"pf_fa_settings`"/>`n        <btn name=`"btn_quit_to_mm`" caption=`"pf_fa_disconnect`"/>`n    </menu_main_mm_host>"
Plan-Literal $xml2 'ui_mm_main_16.xml: Esc menu of the coop host (edit 48)' '<menu_main_mm_host ' `
    "</menu_main_mm>" `
    "</menu_main_mm>`n`n    <!-- COOP: Esc menu of the coop HOST (the engine takes it instead of menu_main_mm when OnServer(); the Save window is ui_coop_save.script) -->`n    <menu_main_mm_host btn_height=`"60`" font=`"ui_font_pf_fa_menu`" align=`"l`" a=`"255`" r=`"214`" g=`"210`" b=`"199`">`n        <btn name=`"btn_ret`" caption=`"pf_fa_return_game`"/>`n        <btn name=`"btn_coop_save`" caption=`"pf_fa_save_game`"/>`n        <btn name=`"btn_options`" caption=`"pf_fa_settings`"/>`n        <btn name=`"btn_quit_to_mm`" caption=`"pf_fa_disconnect`"/>`n    </menu_main_mm_host>"
Plan-Literal $menuScr 'ui_main_menu.script: coop_menu_host() helper (edit 48)' 'local function coop_menu_host()' `
    "class `"main_menu`" (CUIScriptWnd)`n" `
    "-- COOP: true for the HOST of a coop game when a level is loaded: its Esc menu has the Save button (the engine picks menu_main_mm_host by the same OnServer())`nlocal function coop_menu_host()`n`treturn (level.present and level.present()) and not IsGameTypeSingle() and OnServer() == true`nend`n`nclass `"main_menu`" (CUIScriptWnd)`n"
Plan-Literal $menuScr 'ui_main_menu.script: 4 hover zones for the host (edit 48)' 'coop_menu_host() and' `
    "((level.present and level.present()) and 3 or 4)" `
    "((level.present and level.present()) and (coop_menu_host() and 4 or 3) or 4)"
Plan-Literal $menuScr 'ui_main_menu.script: Save button callback (edit 48)' 'self.OnButton_coop_save_clicked,' `
    "self:AddCallback(`"btn_quit_to_mm`"," `
    "self:AddCallback(`"btn_coop_save`",`tui_events.BUTTON_CLICKED,`t`t`t`tself.OnButton_coop_save_clicked,`t`tself) -- COOP: Save button of the coop host`n`tself:AddCallback(`"btn_quit_to_mm`","
Plan-Literal $menuScr 'ui_main_menu.script: Save window handler (edit 48)' 'function main_menu:OnButton_coop_save_clicked()' `
    "function main_menu:OnButton_load_clicked()`n" `
    "-- COOP: Save window of the coop host (ui_coop_save.script)`nfunction main_menu:OnButton_coop_save_clicked()`n`tif self.coop_save_dlg == nil then`n`t`tself.coop_save_dlg = ui_coop_save.coop_save_dialog()`n`t`tself.coop_save_dlg.owner = self`n`tend`n`tself.coop_save_dlg:Refresh()`n`tself.coop_save_dlg:ShowDialog(true)`n`tself:HideDialog()`n`tself:Show(false)`nend`n`nfunction main_menu:OnButton_load_clicked()`n"

# ---- Edit 49: Esc menu: the Q key is ignored inside a coop session. In ui_main_menu.script Q is an instant "quit" (no question); a stray press by the host closes the game and the server for everybody.
#      Solo and the start menu keep it (same test as the Esc check above it: a level is loaded and the game is not single) ----
Plan-Literal $menuScr 'ui_main_menu.script: Q ignored in a coop session (edit 49)' 'COOP: Q quits the game at once' `
    "`t`tif dik == DIK_keys.DIK_Q then`n" `
    "`t`t-- COOP: Q quits the game at once, no question asked. In a coop session (a level is loaded in a multiplayer game: host and clients) it is ignored: one stray key would close the game and the server for everybody`n`t`tif dik == DIK_keys.DIK_Q and not (level.present() and false == IsGameTypeSingle()) then`n"

# ---- Edit 50: Esc menu of the coop HOST: Load button (loadbtn1). The window is ui_coop_load.script (comes with the pack); here: the button in both XMLs, the 5th hover zone, the callback and the handler ----
Plan-Literal $xml1 'ui_mm_main.xml: Load button of the coop host (edit 50)' 'btn_coop_load' `
    "<btn name=`"btn_coop_save`" caption=`"pf_fa_save_game`"/>" `
    "<btn name=`"btn_coop_load`" caption=`"pf_fa_load_game`"/>`n        <btn name=`"btn_coop_save`" caption=`"pf_fa_save_game`"/>"
Plan-Literal $xml1 'ui_mm_main.xml: 5th hover zone (edit 50)' 'main_hover_hit_5 ' `
    "</main_hover_hit_4>" `
    "</main_hover_hit_4>`n    <main_hover_hit_5 x=`"76`" y=`"438`" width=`"260`" height=`"60`" stretch=`"1`"><texture>pf_fa_transparent</texture></main_hover_hit_5>"
Plan-Literal $xml2 'ui_mm_main_16.xml: Load button of the coop host (edit 50)' 'btn_coop_load' `
    "<btn name=`"btn_coop_save`" caption=`"pf_fa_save_game`"/>" `
    "<btn name=`"btn_coop_load`" caption=`"pf_fa_load_game`"/>`n        <btn name=`"btn_coop_save`" caption=`"pf_fa_save_game`"/>"
Plan-Literal $xml2 'ui_mm_main_16.xml: 5th hover zone (edit 50)' 'main_hover_hit_5 ' `
    "</main_hover_hit_4>" `
    "</main_hover_hit_4>`n    <main_hover_hit_5 x=`"76`" y=`"438`" width=`"260`" height=`"60`" stretch=`"1`"><texture>pf_fa_transparent</texture></main_hover_hit_5>"
Plan-Literal $menuScr 'ui_main_menu.script: 5 hover zones for the host (edit 50)' 'coop_menu_host() and 5 or 3' `
    "coop_menu_host() and 4 or 3" `
    "coop_menu_host() and 5 or 3"
Plan-Literal $menuScr 'ui_main_menu.script: Load button callback (edit 50)' 'self.OnButton_coop_load_clicked,' `
    "self:AddCallback(`"btn_quit_to_mm`"," `
    "self:AddCallback(`"btn_coop_load`",`tui_events.BUTTON_CLICKED,`t`t`t`tself.OnButton_coop_load_clicked,`t`tself) -- COOP: Load button of the coop host`n`tself:AddCallback(`"btn_quit_to_mm`","
Plan-Literal $menuScr 'ui_main_menu.script: Load window handler (edit 50)' 'function main_menu:OnButton_coop_load_clicked()' `
    "function main_menu:OnButton_load_clicked()`n" `
    "-- COOP: Load window of the coop host (ui_coop_load.script)`nfunction main_menu:OnButton_coop_load_clicked()`n`tif self.coop_load_dlg == nil then`n`t`tself.coop_load_dlg = ui_coop_load.coop_load_dialog()`n`t`tself.coop_load_dlg.owner = self`n`tend`n`tself.coop_load_dlg:Refresh()`n`tself.coop_load_dlg:ShowDialog(true)`n`tself:HideDialog()`n`tself:Show(false)`nend`n`nfunction main_menu:OnButton_load_clicked()`n"

# ---- Edit 51: layout (layoutfix1). The Esc menu of the coop HOST is the solo pause menu (coop_pause_menu): the same buttons and gaps, Load before Save; the Save and Load buttons open the coop windows.
#      The solo Save window listed savedgames\coop (no FS_RootOnly, the Load window already has it): the coop saves are not solo saves ----
Plan-Literal $menuScr 'ui_main_menu.script: coop_pause_menu helper (edit 51)' 'local function coop_pause_menu()' `
    "class `"main_menu`" (CUIScriptWnd)`n" `
    "-- COOP: layoutfix1 -- the solo pause menu (Lua buttons, the group gaps, Load before Save) is also the Esc menu of the coop HOST; Load and Save open the coop windows`nlocal function coop_pause_menu()`n`treturn coop_solo_alife() or (coop_menu_host() and alife() ~= nil)`nend`n`nclass `"main_menu`" (CUIScriptWnd)`n"
Plan-Literal $menuScr 'ui_main_menu.script: instant hover only outside the pause menu (edit 51)' 'self.use_instant_main_hover = not coop_pause_menu()' `
    "self.use_instant_main_hover = not coop_solo_alife()" `
    "self.use_instant_main_hover = not coop_pause_menu()"
Plan-Literal $menuScr 'ui_main_menu.script: shniaga node (edit 51)' '= not coop_pause_menu() and "shniaga_wnd" or "shniaga_wnd_pause"' `
    "= not coop_solo_alife() and `"shniaga_wnd`" or `"shniaga_wnd_pause`"" `
    "= not coop_pause_menu() and `"shniaga_wnd`" or `"shniaga_wnd_pause`""
Plan-Literal $menuScr 'ui_main_menu.script: use_custom_pause_menu (edit 51)' 'self.use_custom_pause_menu = coop_pause_menu()' `
    "self.use_custom_pause_menu = alife() ~= nil and IsGameTypeSingle()" `
    "self.use_custom_pause_menu = coop_pause_menu()"
Plan-Literal $menuScr 'ui_main_menu.script: no startup EXIT button in the pause menu (edit 51)' 'if not coop_pause_menu() and xml:NodeExist("main_quit", 0) then' `
    "if not coop_solo_alife() and xml:NodeExist(`"main_quit`", 0) then" `
    "if not coop_pause_menu() and xml:NodeExist(`"main_quit`", 0) then"
Plan-Literal $menuScr 'ui_main_menu.script: Save button of the host (edit 51)' 'if coop_menu_host() then -- COOP: the Save button of the host' `
    "function main_menu:OnButton_save_clicked()`n`tif self.save_dlg == nil then`n" `
    "function main_menu:OnButton_save_clicked()`n`tif coop_menu_host() then -- COOP: the Save button of the host opens the coop window`n`t`tself:OnButton_coop_save_clicked()`n`t`treturn`n`tend`n`tif self.save_dlg == nil then`n"
Plan-Literal $menuScr 'ui_main_menu.script: Load button of the host (edit 51)' 'if coop_menu_host() then -- COOP: the Load button of the host' `
    "function main_menu:OnButton_load_clicked()`n`tif self.load_dlg ==nil then`n" `
    "function main_menu:OnButton_load_clicked()`n`tif coop_menu_host() then -- COOP: the Load button of the host opens the coop window`n`t`tself:OnButton_coop_load_clicked()`n`t`treturn`n`tend`n`tif self.load_dlg ==nil then`n"
Plan-Literal $saveScr 'ui_save_dialog.script: solo save list without savedgames\coop (edit 51)' 'FS.FS_RootOnly' `
    "file_list_open_ex(`"`$game_saves`$`",FS.FS_ListFiles,`"*`"..saved_game_extension)" `
    "file_list_open_ex(`"`$game_saves`$`",bit_or(FS.FS_ListFiles,FS.FS_RootOnly),`"*`"..saved_game_extension) -- COOP: root folder only: the coop saves (savedgames\coop) are not solo saves, as in the Load window"

# ---- Edit 52 (det1): the metal detector (hand_radio) for a CLIENT. use1_functor of [hand_radio] is pf_dynamic_stashes.use_metal_detector; on a client it fails at alife() (no A-Life there).
#      A client now asks the host (coop_net.script: detreq), the host finds the nearest stash within 3 m of that player and answers (detbox), the client opens the box. Two hunks: a branch at the start of use_metal_detector, the new functions at the end of the file.
$files52 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$o = @'
function use_metal_detector(detector)
	if not SYSTEM_ENABLED then return false end
	if not db.actor or level.name() ~= LEVEL_NAME then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function use_metal_detector(detector)
	if not SYSTEM_ENABLED then return false end
	if not db.actor or level.name() ~= LEVEL_NAME then return false end
	if alife() == nil then return impl.coop_client_detector(detector) end -- COOP: det1 client branch (a client has no A-Life: the host opens the stash, see the end of the file)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files52 'pf_dynamic_stashes.script: client branch in use_metal_detector (edit 52)' '-- COOP: det1 client branch' $o $n
$o = @'
	state.pending_strange_zombied_loot = {}
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	state.pending_strange_zombied_loot = {}
end

-- COOP: det1 (the metal detector hand_radio for a CLIENT). A client has no A-Life, so the stash cannot be found there. The client asks the host (coop_net.script, tag detreq),
-- the host finds the nearest stash within 3 m of THAT player and makes the search ready (as complete_metal_detector_use does for the host), then answers everybody with
-- "<player id>|<box id>" (tag detbox, box id 0 = nothing near). The client with that id opens the box the normal way; the open sends "boxopen" to the host (coop_net.script).
function impl.coop_det_log(msg)
	pcall(function()
		local f = io.open(getFS():update_path("$logs$", "coop_lua.log"), "a")
		if f then f:write(tostring(msg) .. "\n") f:close() end
	end)
end

-- client: the use1_functor of the detector (the branch at the start of use_metal_detector)
function impl.coop_client_detector(detector)
	local owned = false
	pcall(function()
		local parent = detector:parent()
		owned = parent ~= nil and parent:id() == db.actor:id()
	end)
	if not owned then
		impl.send_detector_news(game.translate_string("lz_nm_action_requires_inventory"))
		return false
	end
	local now = time_global()
	if state.coop_det_wait and now < state.coop_det_wait then return false end
	local menu = ActorMenu and ActorMenu.get_actor_menu and ActorMenu.get_actor_menu() or nil
	if menu and menu:GetMenuMode() == 4 and menu:GetInvBox() then
		impl.send_detector_news(game.translate_string("lz_nm_close_stash_before_action"))
		return false
	end
	state.coop_det_wait = now + 4000
	impl.coop_det_log("[coop-det] client asks the host for the nearest stash")
	coop_net.send_host("detreq", "1")
	return false
end

-- host: a client asked (coop_net.script, detreq)
function coop_on_detector_request(actor_id)
	if alife() == nil or not SYSTEM_ENABLED then return end
	local box_id = 0
	local ok, err = pcall(function()
		if level.name() ~= LEVEL_NAME then return end
		local reg = coop_actor and coop_actor.players and coop_actor.players() or nil
		local player = reg and reg[actor_id] or nil
		if not player then return end
		impl.build_candidate_indexes()
		if #slots == 0 then impl.initialize_slots() end
		impl.find_existing_objects()
		local slot = impl.nearest_retrievable_slot(player:position())
		if not slot or not slot.id then return end
		local server_box = alife():object(slot.id, true)
		if not server_box or not level.object_by_id(slot.id) then return end
		if not impl.prepare_stash_search(slot, server_box) then return end
		box_id = slot.id
	end)
	if not ok then impl.coop_det_log("[coop-det] host error: " .. tostring(err)) end
	impl.coop_det_log("[coop-det] host: player " .. tostring(actor_id) .. " box " .. tostring(box_id))
	coop_net.send("detbox", tostring(actor_id) .. "|" .. tostring(box_id))
end

-- client: the answer of the host (coop_net.script, detbox); only the player who asked reacts
function coop_on_detector_box(payload)
	if alife() ~= nil or not db.actor then return end
	local aid, bid = string.match(payload or "", "^(%d+)|(%d+)$")
	if not aid or tonumber(aid) ~= db.actor:id() then return end
	state.coop_det_wait = nil
	bid = tonumber(bid) or 0
	if bid == 0 then
		impl.detector_no_result()
		return
	end
	local box = level.object_by_id(bid)
	if not box then
		impl.detector_no_result()
		return
	end
	local menu = ActorMenu and ActorMenu.get_actor_menu and ActorMenu.get_actor_menu() or nil
	if menu and menu:GetMenuMode() == 4 and menu:GetInvBox() then
		impl.send_detector_news(game.translate_string("lz_nm_close_stash_before_action"))
		return
	end
	-- the inventory menu must be fully hidden before a box is set (as complete_metal_detector_use does)
	if get_hud() then get_hud():HideActorMenu() end
	box:use(db.actor)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files52 'pf_dynamic_stashes.script: detector request / answer functions (edit 52)' 'function coop_on_detector_request(actor_id)' $o $n

# ---- Edit 53 (talk14): the server A-Life, the Yanov / bunker residents for a CLIENT, the hint news for everybody.
#      (a) gamedata\levels\pripyat_full\alife.spawn = a copy of gamedata\spawns\all.spawn (~100 MB). Without it the server has NO A-Life (log: "alife.spawn not found! No A-life"):
#          every level.spawn anomaly spawns online for ever (FPS 30-40) and the coop A-Life switch cannot work. It is the file install_coop.ps1 -WithALife copies (the copy below is made with the patcher, so the updater does it too).
#      (b) pf_yanov_station / pf_yanov_freedom_residents / pf_scientist_bunker looked at db.actor (= the HOST only): a client alone at Yanov never got the residents. Any living player counts now
#          (coop_actor.any_player_near_xz in the coop pack).
#      (c) the news "the Hawaiian gave the coordinates" (pf_dynamic_stashes: reveal_hint_slot, reveal_detector_slot) is also sent to every client over the "tip" channel of coop_net.script.
$files53_0 = @((Join-Path $GameDir 'gamedata\scripts\pf_yanov_station.script'))
$o = @'
    local position = actor:position()
    local x = position.x - station_center.x
    local z = position.z - station_center.z
    return x * x + z * z <= activation_distance_sqr
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local position = actor:position()
    local x = position.x - station_center.x
    local z = position.z - station_center.z
    if x * x + z * z <= activation_distance_sqr then return true end
    -- COOP: talk14 yanovA: in coop db.actor is the HOST only. A client alone at Yanov (host far away) must wake the residents too: any living player counts.
    local ok, near = pcall(function() return coop_actor.any_player_near_xz(station_center.x, station_center.z, activation_distance_sqr) end)
    return ok and near == true
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files53_0 'pf_yanov_station.script: the residents wake up near ANY player (edit 53)' '-- COOP: talk14 yanovA' $o $n
$files53_1 = @((Join-Path $GameDir 'gamedata\scripts\pf_yanov_station.script'))
$o = @'
    if object ~= nil and db.actor ~= nil then
        if db.actor:is_talking() then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if object ~= nil then
        -- COOP: talk14 yanovB: do not release a resident in front of ANY player (the host may be far away, a client may stand next to it)
        local okp, nearp = pcall(function() return coop_actor.any_player_near_xz(resident.position.x, resident.position.z, nimble_release_distance_sqr) end)
        if okp and nearp == true then return false end
    end
    if object ~= nil and db.actor ~= nil then
        if db.actor:is_talking() then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files53_1 'pf_yanov_station.script: a resident is not released in front of ANY player (edit 53)' '-- COOP: talk14 yanovB' $o $n
$files53_2 = @((Join-Path $GameDir 'gamedata\scripts\pf_yanov_freedom_residents.script'))
$o = @'
    local position = actor:position()
    local x = position.x - settings.station_center.x
    local z = position.z - settings.station_center.z
    return x * x + z * z <= settings.activation_distance_sqr
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local position = actor:position()
    local x = position.x - settings.station_center.x
    local z = position.z - settings.station_center.z
    if x * x + z * z <= settings.activation_distance_sqr then return true end
    -- COOP: talk14 residA: db.actor is the HOST only; any living player near the station counts (a client alone at Yanov).
    local ok, near = pcall(function() return coop_actor.any_player_near_xz(settings.station_center.x, settings.station_center.z, settings.activation_distance_sqr) end)
    return ok and near == true
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files53_2 'pf_yanov_freedom_residents.script: the sitters wake up near ANY player (edit 53)' '-- COOP: talk14 residA' $o $n
$files53_3 = @((Join-Path $GameDir 'gamedata\scripts\pf_scientist_bunker.script'))
$o = @'
    local position = actor:position()
    local x = position.x - bunker_center.x
    local z = position.z - bunker_center.z
    return x * x + z * z <= activation_distance_sqr
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local position = actor:position()
    local x = position.x - bunker_center.x
    local z = position.z - bunker_center.z
    if x * x + z * z <= activation_distance_sqr then return true end
    -- COOP: talk14 bunkerA: db.actor is the HOST only; any living player near the bunker counts (a client alone there).
    local ok, near = pcall(function() return coop_actor.any_player_near_xz(bunker_center.x, bunker_center.z, activation_distance_sqr) end)
    return ok and near == true
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files53_3 'pf_scientist_bunker.script: the residents wake up near ANY player (edit 53)' '-- COOP: talk14 bunkerA' $o $n
$files53_4 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$o = @'
	if not silent then
		news_manager.send_tip(db.actor, message or HINT_MESSAGE, nil, "pf_stash", nil, nil)
	end
	return true
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if not silent then
		news_manager.send_tip(db.actor, message or HINT_MESSAGE, nil, "pf_stash", nil, nil)
		pcall(coop_net.send, "tip", message or HINT_MESSAGE) -- COOP: talk14 hintnewsA: every player sees the hint news (the host above, the clients over the "tip" channel of coop_net.script)
	end
	return true
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files53_4 'pf_dynamic_stashes.script: the hint news goes to every player (edit 53)' '-- COOP: talk14 hintnewsA' $o $n
$files53_5 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$o = @'
	news_manager.send_tip(db.actor, HINT_MESSAGE, nil, "pf_stash", nil, nil)
	return true
end

function impl.hint_point_context(tier)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	news_manager.send_tip(db.actor, HINT_MESSAGE, nil, "pf_stash", nil, nil)
	pcall(coop_net.send, "tip", HINT_MESSAGE) -- COOP: talk14 hintnewsB: every player sees it
	return true
end

function impl.hint_point_context(tier)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files53_5 'pf_dynamic_stashes.script: the detector discovery news goes to every player (edit 53)' '-- COOP: talk14 hintnewsB' $o $n

# --- Edit 63: M73, the stash ambush appears behind the player who searched the stash ---
$files63 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\pf_dynamic_stashes.script'),(Join-Path $GameDir 'gamedata\scripts\pf_dynamic_stashes.script'))
$o = @'
function impl.find_ambush_position()
	local actor_position = db.actor:position()
	local actor_direction = db.actor:direction()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function impl.find_ambush_position()
	-- COOP: m73 ambush_opener -- the ambush comes from behind the player who searched the stash (coop_net.script sets coop_opener_id), not always behind the host
	local who = coop_opener_id and level.object_by_id(coop_opener_id) or db.actor
	local actor_position = who:position()
	local actor_direction = who:direction()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files63 'pf_dynamic_stashes.script: ambush behind the player who searched (edit 63)' '-- COOP: m73 ambush_opener' $o $n
# ---- Edit 54 (pda_hack_alife): guard alife() == nil on a coop client in lz_pda_hacking.script.
$files54 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\lz_pda_hacking.script'),(Join-Path $GameDir 'gamedata\scripts\lz_pda_hacking.script'))

$o = @'
local function actor_owns_item(item)
	if not item or not db.actor then return false end
	local object = alife():object(item:id(), true)
	return object ~= nil and tonumber(object.parent_id) == db.actor:id()
end

local function actual_item_section(item)
	if not item then return nil end
	local object = alife():object(item:id(), true)
	return object and object:section_name() or item:section()
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function actor_owns_item(item)
	if not item or not db.actor then return false end
	if alife() == nil then -- COOP: pda_hack_alife client fallback
		local parent = item:parent()
		return parent ~= nil and parent:id() == db.actor:id()
	end
	local object = alife():object(item:id(), true)
	return object ~= nil and tonumber(object.parent_id) == db.actor:id()
end

local function actual_item_section(item)
	if not item then return nil end
	if alife() == nil then return item:section() end -- COOP: pda_hack_alife client fallback
	local object = alife():object(item:id(), true)
	return object and object:section_name() or item:section()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: actor_owns_item & actual_item_section client fallbacks (edit 54)' '-- COOP: pda_hack_alife client fallback' $o $n

$o = @'
local function replace_actor_item(id, section)
	if not db.actor or not system_ini():section_exist(section) then return false end
	local old = alife():object(tonumber(id), true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function replace_actor_item(id, section)
	if not db.actor or alife() == nil or not system_ini():section_exist(section) then return false end -- COOP: pda_hack_alife_replace
	local old = alife():object(tonumber(id), true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: replace_actor_item alife guard (edit 54)' '-- COOP: pda_hack_alife_replace' $o $n

$o = @'
	local item_id = item:id()
	local server_item = alife():object(item_id, true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local item_id = item:id()
	if alife() == nil then -- COOP: pda_hack_alife_usb
		message("lz_ph_usb_install_failed")
		return false
	end
	local server_item = alife():object(item_id, true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: USB install alife guard (edit 54)' '-- COOP: pda_hack_alife_usb' $o $n

$o = @'
			usb_install_pending = false
			if not db.actor then return end
			local current = alife():object(item_id, true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			usb_install_pending = false
			if not db.actor or alife() == nil then return end -- COOP: pda_hack_alife_usb_cb
			local current = alife():object(item_id, true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: USB install callback alife guard (edit 54)' '-- COOP: pda_hack_alife_usb_cb' $o $n

$o = @'
	local server_actor = db.actor and alife():object(db.actor:id(), true) or nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local server_actor = (db.actor and alife() ~= nil) and alife():object(db.actor:id(), true) or nil -- COOP: pda_hack_alife_scan
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: scan_reflash_inventory alife guard (edit 54)' '-- COOP: pda_hack_alife_scan' $o $n

$o = @'
local function find_actor_item(id, section)
	if not db.actor then return nil end
	local object = alife():object(tonumber(id), true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function find_actor_item(id, section)
	if not db.actor or alife() == nil then return nil end -- COOP: pda_hack_alife_find
	local object = alife():object(tonumber(id), true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: find_actor_item alife guard (edit 54)' '-- COOP: pda_hack_alife_find' $o $n

$o = @'
	local found = scan_reflash_inventory()
	local target = failed_section and found[failed_section] or nil
	local server_module = alife():object(module:id(), true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local found = scan_reflash_inventory()
	local target = failed_section and found[failed_section] or nil
	if alife() == nil then -- COOP: pda_hack_alife_reflash
		message("lz_ph_reflash_no_target")
		return false
	end
	local server_module = alife():object(module:id(), true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: use_reflash_section alife guard (edit 54)' '-- COOP: pda_hack_alife_reflash' $o $n

$o = @'
local function open_hacking_dialog(request, pda_id, pda_section, usb)
	if request ~= open_request then return end
	local server_pda = alife():object(pda_id, true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function open_hacking_dialog(request, pda_id, pda_section, usb)
	if request ~= open_request then return end
	if alife() == nil then -- COOP: pda_hack_alife_open
		message("lz_ph_open_failed")
		return
	end
	local server_pda = alife():object(pda_id, true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files54 'lz_pda_hacking.script: open_hacking_dialog alife guard (edit 54)' '-- COOP: pda_hack_alife_open' $o $n

# ---- Edit 55 (winter_melt_alife): guard alife() == nil on a coop client in pf_winter_melt.script.
# The ~winter addon is not in every Kord build: without pf_winter_melt.script the edit is skipped (Plan-LiteralMultiIfInstalled), it is not a problem.
$files55 = @((Join-Path $GameDir 'ixr_addons\~winter\scripts\pf_winter_melt.script'),(Join-Path $GameDir 'gamedata\scripts\pf_winter_melt.script'))

$o = @'
    -- One snapshot per load, never a full ALife traversal in the update loop.
    local ini=system_ini()
    for _,server in alife():objects() do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    -- One snapshot per load, never a full ALife traversal in the update loop.
    if alife() == nil then return end -- COOP: winter_melt_alife_init
    local ini=system_ini()
    for _,server in alife():objects() do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $files55 'pf_winter_melt.script: initialize() alife guard (edit 55)' '-- COOP: winter_melt_alife_init' $o $n

$o = @'
local function discover(position,now)
    state.next_scan=now+750
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function discover(position,now)
    if alife() == nil then return end -- COOP: winter_melt_alife_discover
    state.next_scan=now+750
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $files55 'pf_winter_melt.script: discover() alife guard (edit 55)' '-- COOP: winter_melt_alife_discover' $o $n

$o = @'
function update(actor,options,position,precipitation,now,surface_allows_melt)
    if level.name()~="pripyat_full" then reset();return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function update(actor,options,position,precipitation,now,surface_allows_melt)
    if level.name()~="pripyat_full" then reset();return end
    if alife() == nil then return end -- COOP: winter_melt_alife_update
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $files55 'pf_winter_melt.script: update() alife guard (edit 55)' '-- COOP: winter_melt_alife_update' $o $n

# ---- Edit 56 (talk17): the car tip of Nimble (pf_yanov_nimble_dialog.script) for EVERY player.
# The red mark of a bought car was put on the host map only. Now the script tells coop_net.script (nimble_mark / nimble_unmark / nimble_tick, in the coop pack), the host sends the list
# to the clients (channel nimblemk), a client puts the mark by the coordinates, and ANY living player within 5 m of the car clears it for everybody.
$files56 = @((Join-Path $GameDir 'gamedata\scripts\pf_yanov_nimble_dialog.script'))

$o = @'
local function remove_map_spots(object_id, marker_type)
	while level.map_has_object_spot(object_id, marker_type) ~= 0 do
		level.map_remove_object_spot(object_id, marker_type)
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function remove_map_spots(object_id, marker_type)
	while level.map_has_object_spot(object_id, marker_type) ~= 0 do
		level.map_remove_object_spot(object_id, marker_type)
	end
	pcall(function() coop_net.nimble_unmark(object_id, marker_type) end) -- COOP: talk17 nimble_unmark
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files56 'pf_yanov_nimble_dialog.script: remove_map_spots (edit 56)' '-- COOP: talk17 nimble_unmark' $o $n

$o = @'
			sale.marker_hint
		)
	end
end

local function current_game_seconds()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
			sale.marker_hint
		)
	end
	pcall(function() coop_net.nimble_mark(object_id, sale.marker_type, sale.marker_hint) end) -- COOP: talk17 nimble_mark
end

local function current_game_seconds()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files56 'pf_yanov_nimble_dialog.script: ensure_vehicle_marker (edit 56)' '-- COOP: talk17 nimble_mark' $o $n

$o = @'
	if dx * dx + dy * dy + dz * dz <= sale.marker_reveal_distance_sqr then
		remove_map_spots(object_id, sale.legacy_marker_type)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	-- COOP: talk17 nimble_near: db.actor is the HOST only. In coop the mark of the car is for everybody and any living player within the distance clears it.
	local coop_near = false
	pcall(function() coop_near = coop_net.nimble_player_near(vehicle_position, sale.marker_reveal_distance_sqr) == true end)
	if dx * dx + dy * dy + dz * dz <= sale.marker_reveal_distance_sqr or coop_near then
		remove_map_spots(object_id, sale.legacy_marker_type)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files56 'pf_yanov_nimble_dialog.script: update_vehicle_sale_marker (edit 56)' '-- COOP: talk17 nimble_near' $o $n

$o = @'
	for _, sale in pairs(runtime.pending_fuel) do
		update_vehicle_sale_fuel(sale)
	end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	for _, sale in pairs(runtime.pending_fuel) do
		update_vehicle_sale_fuel(sale)
	end
	pcall(function() coop_net.nimble_tick() end) -- COOP: talk17 nimble_tick
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files56 'pf_yanov_nimble_dialog.script: update_vehicle_sales (edit 56)' '-- COOP: talk17 nimble_tick' $o $n

# ---- Edit 57 (ordsave1): the orders of the CLIENTS go into the world save (lz_orders.script, host side only, no DLL).
# The save held only the host lists; the lists of the clients lived in the memory of the host and were lost at every load (a client lost its order after a restart).
# Now they travel as ONE string in the pstor of the host actor (coop_saves.script npcmem1 puts that table into the slot) and are restored in initialize_state.
$files57 = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\lz_orders.script'))

$o = @'
	xr_logic.pstor_store(db.actor, COUNTER_KEY, order_counter)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	xr_logic.pstor_store(db.actor, COUNTER_KEY, order_counter)
	-- COOP: ordsave1 -- the lists of the clients travel in the same pstor (the world save carries it, coop_saves.script npcmem1)
	local coop_ok, coop_err = pcall(function()
		local coop_text = impl.coop_encode_clients()
		xr_logic.pstor_store(db.actor, impl.coop_clients_key, coop_text)
	end)
	if not coop_ok then impl.coop_log("[coop-orders] ordsave1: the client lists were NOT saved: " .. tostring(coop_err)) end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files57 'lz_orders.script: orders of the clients in the save (edit 57, hunk 1/4 (save_state writes the client lists))' '-- COOP: ordsave1 -- the lists of the clients travel in the same pstor' $o $n

$o = @'
	if lists then return lists.active, lists.pending end
	return active, pending
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	if lists then return lists.active, lists.pending end
	return active, pending
end

-- COOP: ordsave1 -- the orders of the CLIENTS go into the world save too. The save used to hold only the host lists, the lists of the clients lived in
-- the memory of the host and were lost at every load (a client lost its order after the game was restarted). One string in the pstor of the host actor
-- (coop_saves.script npcmem1 puts that table into the slot): "1#" then one record per client joined by "#"; a record is
-- <key escaped>|<active>|<pending>, active / pending in the same text format as the host lists. The host key is not written (its lists have their own
-- keys); a client is written only while it has an order.
impl.coop_clients_key = "lz_orders_coop_clients"

function impl.coop_key_escape(key)
	return (string.gsub(tostring(key), "[^A-Za-z0-9_%.%-]", function(c) return string.format("%%%02X", string.byte(c)) end))
end

function impl.coop_key_unescape(text)
	return (string.gsub(text, "%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end))
end

function impl.coop_encode_clients()
	local keys = {}
	for key, lists in pairs(coop_players) do
		if key ~= coop_host_key and (#lists.active > 0 or #lists.pending > 0) then table.insert(keys, key) end
	end
	table.sort(keys)
	local records = {}
	for _, key in ipairs(keys) do
		local lists = coop_players[key]
		local active_parts, pending_parts = {}, {}
		for _, order in ipairs(lists.active) do
			table.insert(active_parts, table.concat({
				order.id, order.template_id, tostring(order.accepted_at),
				tostring(order.deadline_at), order.point_id, tostring(impl.order_reward(order))
			}, ","))
		end
		for _, order in ipairs(lists.pending) do
			table.insert(pending_parts, table.concat({
				order.id, order.template_id, tostring(order.delivered_at),
				tostring(order.payment_at), order.point_id, tostring(impl.order_reward(order))
			}, ","))
		end
		table.insert(records, impl.coop_key_escape(key) .. "|" .. table.concat(active_parts, ";") .. "|" .. table.concat(pending_parts, ";"))
	end
	return "1#" .. table.concat(records, "#")
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files57 'lz_orders.script: orders of the clients in the save (edit 57, hunk 2/4 (encode helpers))' 'impl.coop_clients_key = "lz_orders_coop_clients"' $o $n

$o = @'
local function used_templates()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
-- COOP: ordsave1 -- HOST: the saved lists of the clients come back (called at the end of initialize_state, after the host lists are registered)
function impl.coop_load_clients()
	local text = tostring(xr_logic.pstor_retrieve(db.actor, impl.coop_clients_key, "") or "")
	local body = string.match(text, "^1#(.*)$")
	if not body or body == "" then return end
	for _, record in ipairs(split(body, "#")) do
		local fields = split(record, "|")
		local key = fields[1] and impl.coop_key_unescape(fields[1]) or nil
		if key and key ~= "" and #fields >= 3 then
			if key == coop_host_key then
				-- the save was made by another host: this player is the host now, the old client lists are not used
				impl.coop_log("[coop-orders] ordsave1: the saved orders of [" .. key .. "] are skipped: this player is the host now")
			else
				local restored_active = decode_orders(fields[2], false, false)
				local restored_pending = decode_orders(fields[3], true, false)
				coop_players[key] = { active = restored_active, pending = restored_pending }
				impl.coop_log(string.format("[coop-orders] ordsave1: restored the orders of [%s]: active=%d pending=%d",
					key, #restored_active, #restored_pending))
			end
		end
	end
end

local function used_templates()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files57 'lz_orders.script: orders of the clients in the save (edit 57, hunk 3/4 (loader))' 'function impl.coop_load_clients()' $o $n

$o = @'
	impl.coop_register_host() -- COOP: personal orders, the loaded lists are the host lists
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	impl.coop_register_host() -- COOP: personal orders, the loaded lists are the host lists
	impl.coop_load_clients() -- COOP: ordsave1 (the saved lists of the clients)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files57 'lz_orders.script: orders of the clients in the save (edit 57, hunk 4/4 (initialize_state calls the loader))' 'impl.coop_load_clients() -- COOP: ordsave1 (the saved lists' $o $n

# ---- Edit 58 (skad1): guard alife() == nil on a coop client in ~pf-skad scripts (dev.152+).
# The ~pf-skad addon is not in dev.148: without the target file each edit is skipped (Plan-LiteralMultiIfInstalled).
$skadKit = @((Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_kit.script'))

$o = @'
    while k[key]<total do
        local n=math.min(size,total-k[key])
        if not alife():create_ammo(ammo,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id(),n) then return end
        k[key]=k[key]+n
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local sim=alife(); if not sim then return end -- COOP: skad1 give_rounds
    while k[key]<total do
        local n=math.min(size,total-k[key])
        if not sim:create_ammo(ammo,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id(),n) then return end
        k[key]=k[key]+n
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadKit 'pf_skad_kit.script: give_rounds() alife guard (edit 58)' '-- COOP: skad1 give_rounds' $o $n

$o = @'
local function return_item(id,section,g,key,deferred)
    if not id then return true end
    local server=alife():object(id,true)
    if not server or server:section_name()~=section or server.parent_id~=db.actor:id() then return true end
    if not g[key] and owned(id,section) then
        local held=db.actor:active_item()
        if held and held:id()==id then
            db.actor:activate_slot(0)
            return false
        end
        g[key]=true
        alife():release(server,true)
        if not deferred then news_manager.relocate_item(db.actor,"out",section,1) end
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function return_item(id,section,g,key,deferred)
    if not id then return true end
    local sim=alife(); if not sim then return true end -- COOP: skad1 return_item
    local server=sim:object(id,true)
    if not server or server:section_name()~=section or server.parent_id~=db.actor:id() then return true end
    if not g[key] and owned(id,section) then
        local held=db.actor:active_item()
        if held and held:id()==id then
            db.actor:activate_slot(0)
            return false
        end
        g[key]=true
        sim:release(server,true)
        if not deferred then news_manager.relocate_item(db.actor,"out",section,1) end
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadKit 'pf_skad_kit.script: return_item() alife guard (edit 58)' '-- COOP: skad1 return_item' $o $n

$skadPatrol = @((Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_patrol.script'))

$o = @'
    for i,site in ipairs(sites) do places[i]=level.vertex_position(site[2]) end
    for _,obj in alife():objects() do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local sim=alife(); if not sim then return end -- COOP: skad1 select_site
    for i,site in ipairs(sites) do places[i]=level.vertex_position(site[2]) end
    for _,obj in sim:objects() do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadPatrol 'pf_skad_patrol.script: select_site() alife guard (edit 58)' '-- COOP: skad1 select_site' $o $n

$skadRomka = @((Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_romka.script'))

$o = @'
    local a=db.actor
    if not alife():create(section,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id()) then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local a=db.actor
    local sim=alife(); if not sim then return end -- COOP: skad1 romka give
    if not sim:create(section,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id()) then return end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadRomka 'pf_skad_romka.script: give() alife guard (edit 58)' '-- COOP: skad1 romka give' $o $n

$skadSweep = @((Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_sweep.script'))

$o = @'
    local actor,sim,ini=db.actor,alife(),system_ini()
    local pool={}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local actor,sim,ini=db.actor,alife(),system_ini()
    if not sim then return end -- COOP: skad1 finish_report
    local pool={}
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadSweep 'pf_skad_sweep.script: finish_report() alife guard (edit 58)' '-- COOP: skad1 finish_report' $o $n

$o = @'
        local section="wpn_skad_vss"
        local item=alife():create(section,actor:position(),actor:level_vertex_id(),actor:game_vertex_id(),actor:id())
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        local section="wpn_skad_vss"
        local sim=alife(); if not sim then return end -- COOP: skad1 claim_reward
        local item=sim:create(section,actor:position(),actor:level_vertex_id(),actor:game_vertex_id(),actor:id())
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadSweep 'pf_skad_sweep.script: claim_reward() alife guard (edit 58)' '-- COOP: skad1 claim_reward' $o $n

$skadFront = @((Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_front.script'))

$o = @'
        local sim,id=alife(),npc:id()
        local body=sim:object(id,true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        local sim,id=alife(),npc:id()
        if not sim then return end -- COOP: skad1 create_release_item
        local body=sim:object(id,true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadFront 'pf_skad_front.script: create_release_item() alife guard (edit 58)' '-- COOP: skad1 create_release_item' $o $n

$skadMain = @((Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skadovsk.script'))

$o = @'
    if runtime.tower and runtime.tower.phase~="offer" then pf_skad_orders.update_tower(now,runtime) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if runtime.tower and runtime.tower.phase~="offer" and alife() then pf_skad_orders.update_tower(now,runtime) end -- COOP: skad1 update_tower
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $skadMain 'pf_skadovsk.script: update_tower() alife guard (edit 58)' '-- COOP: skad1 update_tower' $o $n

# Edit 58: Skadovsk (~pf-skad) Phase 1 co-op patch (alife() == nil guards, crew neutrality to all living players, nearest-player proximity).
$skad = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts'
$skadOrders  = @((Join-Path $skad 'pf_skad_orders.script'))
$skadPatrol  = @((Join-Path $skad 'pf_skad_patrol.script'))
$skadRomka   = @((Join-Path $skad 'pf_skad_romka.script'))
$skadTower   = @((Join-Path $skad 'pf_skad_tower.script'))
$skadWalk    = @((Join-Path $skad 'pf_skad_walk.script'))
$skadFront   = @((Join-Path $skad 'pf_skad_front.script'))
$skadBandits = @((Join-Path $skad 'pf_skad_bandits.script'))
$skadMain    = @((Join-Path $skad 'pf_skadovsk.script'))

# 2a.1: pf_skad_orders.script (resident)
$o = @'
local function resident(ids,sec)
    local obj=ids[sec] and alife():object(ids[sec],true)
    if obj and obj:section_name()==sec then return obj.id end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function resident(ids,sec)
    local sim=alife(); if not sim then return end -- COOP: skad2 orders_resident
    local obj=ids[sec] and sim:object(ids[sec],true)
    if obj and obj:section_name()==sec then return obj.id end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadOrders 'pf_skad_orders.script: alife()==nil guard in resident (edit 58)' '-- COOP: skad2 orders_resident' $o $n

# 2a.2: pf_skad_patrol.script (objective)
$o = @'
local function objective(order,skull)
    local sim=alife()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function objective(order,skull)
    local sim=alife(); if not sim then return end -- COOP: skad2 patrol_obj
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadPatrol 'pf_skad_patrol.script: alife()==nil guard in objective (edit 58)' '-- COOP: skad2 patrol_obj' $o $n

# 2a.3: pf_skad_patrol.script (sync)
$o = @'
    if not order.clear then
        local obj=alife():object(target,true)
        if not obj then return end
        obj:visible_for_map(true)
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not order.clear then
        local sim=alife(); if not sim then return end -- COOP: skad2 patrol_sync
        local obj=sim:object(target,true)
        if not obj then return end
        obj:visible_for_map(true)
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadPatrol 'pf_skad_patrol.script: alife()==nil guard in sync (edit 58)' '-- COOP: skad2 patrol_sync' $o $n

# 2a.4: pf_skad_romka.script (sync)
$o = @'
        if phase>=report then
            local server=alife():object(target,true)
            if not server or server:section_name()~=veteran then return end
            server:visible_for_map(true)
        end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if phase>=report then
            local sim=alife(); if not sim then return end -- COOP: skad2 romka_sync
            local server=sim:object(target,true)
            if not server or server:section_name()~=veteran then return end
            server:visible_for_map(true)
        end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRomka 'pf_skad_romka.script: alife()==nil guard in sync (edit 58)' '-- COOP: skad2 romka_sync' $o $n

# 2a.5a: pf_skad_tower.script (pickup)
$o = @'
local function pickup(s)
    local a,sim=db.actor,alife()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function pickup(s)
    local a,sim=db.actor,alife()
    if not sim then return end -- COOP: skad2 tower_pick
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: alife()==nil guard in pickup (edit 58)' '-- COOP: skad2 tower_pick' $o $n

# 2a.5b: pf_skad_tower.script (ambush)
$o = @'
local function ambush(s,now)
    local sim=alife()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function ambush(s,now)
    local sim=alife(); if not sim then return end -- COOP: skad2 tower_ambush
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: alife()==nil guard in ambush (edit 58)' '-- COOP: skad2 tower_ambush' $o $n

# 2a.5c: pf_skad_tower.script (reward)
$o = @'
local function reward(s)
    local a=db.actor
    local size=system_ini():r_u32(s.ammo,"box_size")
    if size<1 then return end
    while s.paid<300 do
        local n=math.min(300-s.paid,size)
        if not alife():create_ammo(s.ammo,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id(),n) then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function reward(s)
    local a=db.actor
    local sim=alife(); if not sim then return end -- COOP: skad2 tower_reward
    local size=system_ini():r_u32(s.ammo,"box_size")
    if size<1 then return end
    while s.paid<300 do
        local n=math.min(300-s.paid,size)
        if not sim:create_ammo(s.ammo,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id(),n) then return end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: alife()==nil guard in reward (edit 58)' '-- COOP: skad2 tower_reward' $o $n

# 2a.6: pf_skad_walk.script (pay)
$o = @'
local function pay(s)
    local a=db.actor
    local capacity=system_ini():r_u32(s.ammo,"box_size")
    if capacity<1 then return end
    while s.paid<s.total do
        local n=math.min(capacity,s.total-s.paid)
        local box=alife():create_ammo(s.ammo,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id(),n)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function pay(s)
    local a=db.actor
    local sim=alife(); if not sim then return end -- COOP: skad2 walk_pay
    local capacity=system_ini():r_u32(s.ammo,"box_size")
    if capacity<1 then return end
    while s.paid<s.total do
        local n=math.min(capacity,s.total-s.paid)
        local box=sim:create_ammo(s.ammo,a:position(),a:level_vertex_id(),a:game_vertex_id(),a:id(),n)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: alife()==nil guard in pay (edit 58)' '-- COOP: skad2 walk_pay' $o $n

# 2a.7: pf_skad_front.script (stand_down)
$o = @'
    local sim=alife()
    if not f.home then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local sim=alife(); if not sim then return end -- COOP: skad2 front_stand
    if not f.home then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFront 'pf_skad_front.script: alife()==nil guard in stand_down (edit 58)' '-- COOP: skad2 front_stand' $o $n

# 2a.8: pf_skadovsk.script (remove_indoor_torch)
$o = @'
    local sim = alife()
    local item = sim:object(torch:id(),true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local sim = alife(); if not sim then return end -- COOP: skad2 indoor_torch
    local item = sim:object(torch:id(),true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMain 'pf_skadovsk.script: alife()==nil guard in remove_indoor_torch (edit 58)' '-- COOP: skad2 indoor_torch' $o $n

# 2b.1: pf_skadovsk.script (prepare neutrality for all living players)
$o = @'
    o:set_relation(game_object.neutral,db.actor)
    o:force_set_goodwill(0,db.actor)
    db.actor:set_relation(game_object.neutral,o)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    o:set_relation(game_object.neutral,db.actor)
    o:force_set_goodwill(0,db.actor)
    db.actor:set_relation(game_object.neutral,o)
    -- COOP: skad2 prepare_all: keep Skadovsk crew neutral to every living player
    pcall(function()
        for _, pl in pairs(coop_actor.players()) do
            if pl ~= db.actor and pl:alive() then
                o:set_relation(game_object.neutral,pl)
                o:force_set_goodwill(0,pl)
                pl:set_relation(game_object.neutral,o)
            end
        end
    end)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMain 'pf_skadovsk.script: keep crew neutral to all living players (edit 58)' '-- COOP: skad2 prepare_all' $o $n

# 2b.2: pf_skadovsk.script (near_all)
$o = @'
    if not loading and not db.actor:is_talking() and (a.x+960)^2+(a.z+1358)^2<30^2 then
        pf_skad_sweep.bind_romka()
    end
    local near = (a.x-620)^2+(a.z-1381)^2 <= 150^2
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    -- COOP: skad2 near_all: any living player near Romka or Skadovsk counts
    local okr, near_romka = pcall(function() return coop_actor.any_player_near_xz(-960,-1358,30^2) end)
    if not loading and not db.actor:is_talking() and ((a.x+960)^2+(a.z+1358)^2<30^2 or (okr and near_romka)) then
        pf_skad_sweep.bind_romka()
    end
    local okn, near_skad = pcall(function() return coop_actor.any_player_near_xz(620,1381,150^2) end)
    local near = (a.x-620)^2+(a.z-1381)^2 <= 150^2 or (okn and near_skad)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMain 'pf_skadovsk.script: any living player near Romka or Skadovsk counts (edit 58)' '-- COOP: skad2 near_all' $o $n

# 2b.3: pf_skadovsk.script (keep_near_all)
$o = @'
            if runtime.returned then pf_skad_front.keep_near(sim,s,r,(a.x-622)^2+(a.z-1382)^2<=55^2) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
            if runtime.returned then
                local okk, nk = pcall(function() return coop_actor.any_player_near_xz(622,1382,55^2) end) -- COOP: skad2 keep_near_all
                pf_skad_front.keep_near(sim,s,r,(a.x-622)^2+(a.z-1382)^2<=55^2 or (okk and nk))
            end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMain 'pf_skadovsk.script: keep_near counts any living player (edit 58)' '-- COOP: skad2 keep_near_all' $o $n

# 2b.4: pf_skad_bandits.script (bandits_needed)
$o = @'
function needed(a)
    return near(a) or pf_skad_sweep.bandits_requested()
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function needed(a)
    local ok, np = pcall(function() return coop_actor.any_player_near_xz(-833,-1479,130^2) end) -- COOP: skad2 bandits_needed
    return near(a) or (ok and np) or pf_skad_sweep.bandits_requested()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadBandits 'pf_skad_bandits.script: needed counts any living player (edit 58)' '-- COOP: skad2 bandits_needed' $o $n

# 2b.5: pf_skad_front.script (check_leave_all)
$o = @'
    local away=(p.x-622)^2+(p.z-1382)^2>55^2
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local okw, nw = pcall(function() return coop_actor.any_player_near_xz(622,1382,55^2) end) -- COOP: skad2 check_leave_all
    local away=(p.x-622)^2+(p.z-1382)^2>55^2 and not (okw and nw)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFront 'pf_skad_front.script: check_leave counts any living player (edit 58)' '-- COOP: skad2 check_leave_all' $o $n

# 2b.6: lz_nm_core.script (alife()==nil guard in server_object)
$lzCore = @((Join-Path $GameDir 'ixr_addons\zz_main\scripts\lz_nm_core.script'))
$o = @'
function server_object(item)
	return item and alife():object(item:id(), true) or nil
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function server_object(item)
	local sim = alife(); if not sim then return nil end -- COOP: skad2 lz_nm_server_object
	return item and sim:object(item:id(), true) or nil
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $lzCore 'lz_nm_core.script: alife()==nil guard in server_object (edit 58)' '-- COOP: skad2 lz_nm_server_object' $o $n

# 2b.7: pf_skad_orders.script (host-only guard on ask_novikov)
$o = @'
function ask_novikov()
    local s=state()
    return s~=nil and s.tri=="novikov" and db.actor:has_info("pf_novikov_upgrade_intro_done")
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function ask_novikov()
    local s=state()
    if coop_talk and coop_talk.is_remote_actor and coop_talk.is_remote_actor() then return false end -- COOP: skad2 orders_novikov_host
    return s~=nil and s.tri=="novikov" and db.actor:has_info("pf_novikov_upgrade_intro_done")
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadOrders 'pf_skad_orders.script: host-only guard in ask_novikov (edit 58)' '-- COOP: skad2 orders_novikov_host' $o $n

# --- Edit 61: the guard Kabanov notices ANY player; everybody within 10 m of that player listens ---
$skadGate = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_gate.script'
$o = @'
    local p = actor:position()
    if p:distance_to_sqr(post.pos)>12^2 then return now+500 end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local who = actor -- COOP: skad5 gate_who
    if coop_talk and coop_talk.approacher then who = coop_talk.approacher(on_approach,post.pos) or actor end
    local p = who:position()
    if p:distance_to_sqr(post.pos)>12^2 then return now+500 end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: any player is noticed (edit 61)' '-- COOP: skad5 gate_who' $o $n
$o = @'
    slot.manager:set_state("threat",nil,nil,{look_object=db.actor},{fast_set=true})
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local seen = scene and scene.who and level.object_by_id(scene.who) or db.actor -- COOP: skad5 gate_look
    slot.manager:set_state("threat",nil,nil,{look_object=seen},{fast_set=true})
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: the guard looks at that player (edit 61)' '-- COOP: skad5 gate_look' $o $n
$o = @'
slot.manager.look_object~=actor:id()) then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
slot.manager.look_object~=(scene.who or actor:id())) then -- COOP: skad5 gate_keep
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: keep looking (edit 61)' '-- COOP: skad5 gate_keep' $o $n
$o = @'
    scene = {id=id,slot=slot,post=post,face_post=face_post}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    scene = {id=id,slot=slot,post=post,face_post=face_post,who=who:id()} -- COOP: skad5 gate_scene
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: remember the player (edit 61)' '-- COOP: skad5 gate_scene' $o $n
$o = @'
    actor:run_talk_dialog(npc,true)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if coop_talk and coop_talk.npc_starts then coop_talk.npc_starts(10,who) end -- COOP: skad5 gate_group
    actor:run_talk_dialog(npc,true)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: group listens within 10 m (edit 61)' '-- COOP: skad5 gate_group' $o $n

# --- Edit 62: the controller slow motion closes the windows and hides the HUD ---
$skadLoft = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_loft.script'
$o = @'
    level.set_global_time_factor(rt.slow)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    level.set_global_time_factor(rt.slow)
    level.hide_indicators() -- COOP: skad5 loft_hud_off
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: hide HUD in slow motion (edit 62)' '-- COOP: skad5 loft_hud_off' $o $n
$o = @'
        rt.normal,rt.slow=nil,nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        rt.normal,rt.slow=nil,nil
        level.show_indicators() -- COOP: skad5 loft_hud_on
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: restore HUD (edit 62)' '-- COOP: skad5 loft_hud_on' $o $n

# --- Edit 59: Skadovsk Phase 2a (warehouse cutscene FX + 15h skip guard + 8 solo teleport scripts) ---
$skadWh     = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_warehouse.script'
$skadForm   = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_formation.script'
$skadUnder  = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_undercover.script'
$skadFront  = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_front.script'
$skadMarch  = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_march.script'
$skadRescue = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_rescue.script'
$skadFriend = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_friend.script'
$skadPast   = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_past.script'
$skadWalk   = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_walk.script'

# 59.1: pf_skad_warehouse.script
$o = @'
    if not rt or not rt.locked then return end
    rt.locked=nil
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not rt or not rt.locked then return end
    if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("unlock") end -- COOP: skad3 wh_unlock
    rt.locked=nil
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: unlock broadcast (edit 59)' '-- COOP: skad3 wh_unlock' $o $n

$o = @'
    level.add_pp_effector("black.ppe",dark,true)
    for i,side in ipairs(sides) do
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    level.add_pp_effector("black.ppe",dark,true)
    if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("curtain") end -- COOP: skad3 wh_curtain
    for i,side in ipairs(sides) do
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: curtain broadcast (edit 59)' '-- COOP: skad3 wh_curtain' $o $n

$o = @'
            if rt.skip_guard then db.actor:invulnerable(true) end
            level.change_game_time(0,15,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
            if rt.skip_guard then db.actor:invulnerable(true) end
            if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("skip") end -- COOP: skad3 wh_skip
            level.change_game_time(0,15,0)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: skip guard broadcast (edit 59)' '-- COOP: skad3 wh_skip' $o $n

$o = @'
        if not rt.moved then
            db.actor:set_actor_position(vector():set(origin))
            db.actor:actor_look_at_point(axis)
            rt.moved=true
        end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if not rt.moved then
            db.actor:set_actor_position(vector():set(origin))
            db.actor:actor_look_at_point(axis)
            if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(origin), axis) end -- COOP: skad3 wh_tp
            rt.moved=true
        end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: warehouse teleport broadcast (edit 59)' '-- COOP: skad3 wh_tp' $o $n

$o = @'
    level.add_cam_effector2([[camera_effects\pf_skad_warehouse.anm]],lens,false,"",51)
    -- The camera is absolute, so the actor's current crouch doesn't shift the shot.
    db.actor:actor_look_at_point(axis)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    level.add_cam_effector2([[camera_effects\pf_skad_warehouse.anm]],lens,false,"",51)
    -- The camera is absolute, so the actor's current crouch doesn't shift the shot.
    db.actor:actor_look_at_point(axis)
    if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("play") end -- COOP: skad3 wh_play
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: play broadcast (edit 59)' '-- COOP: skad3 wh_play' $o $n

$o = @'
        level.set_pp_effector_factor(dark,shade)
    elseif not rt.lit then
        level.remove_pp_effector(dark)
        rt.lit=true
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        level.set_pp_effector_factor(dark,shade)
        if alife() and coop_net and coop_net.skad_wh and math.abs(shade-(rt.last_shade or -1))>0.03 then -- COOP: skad3 wh_shade
            rt.last_shade=shade
            coop_net.skad_wh("shade", string.format("%.3f", shade))
        end
    elseif not rt.lit then
        level.remove_pp_effector(dark)
        if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("lit") end
        rt.lit=true
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: shade/lit broadcast (edit 59)' '-- COOP: skad3 wh_shade' $o $n

$o = @'
        rt.lines:Show(true)
        if n>=7 and not rt.primed then
            pf_skad_base.prepare_blasts(runtime)
            rt.primed=true
        end
        if n==8 and not w.blast then
            -- No audio handle is needed for the quest to progress.
            w.fuse=math.max(0,(rt.music or (rt.play+blast_at-accent))+accent-now)
            effects.last=now
        end
    elseif elapsed%5000>4550 or (n==6 and t>=29400) then
        rt.lines:Show(false)
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        rt.lines:Show(true)
        rt.sub_hidden=false
        if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("sub", name .. ";" .. ("pf_skad_scene_"..n)) end -- COOP: skad3 wh_sub
        if n>=7 and not rt.primed then
            pf_skad_base.prepare_blasts(runtime)
            rt.primed=true
        end
        if n==8 and not w.blast then
            -- No audio handle is needed for the quest to progress.
            w.fuse=math.max(0,(rt.music or (rt.play+blast_at-accent))+accent-now)
            effects.last=now
        end
    elseif elapsed%5000>4550 or (n==6 and t>=29400) then
        rt.lines:Show(false)
        if not rt.sub_hidden then
            rt.sub_hidden=true
            if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("subhide") end
        end
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: subtitles broadcast (edit 59)' '-- COOP: skad3 wh_sub' $o $n

$o = @'
        w.echoes=w.echoes+1
        local boom=sound_object(sites[1+w.echoes%2][4])
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        w.echoes=w.echoes+1
        if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("echo", tostring(w.echoes)) end -- COOP: skad3 wh_echo
        local boom=sound_object(sites[1+w.echoes%2][4])
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: echo broadcast (edit 59)' '-- COOP: skad3 wh_echo' $o $n

$o = @'
    w.blast=stage
    local pos=vector():set(p[1],p[2],p[3])
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    w.blast=stage
    if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("blast", tostring(stage)) end -- COOP: skad3 wh_blast
    local pos=vector():set(p[1],p[2],p[3])
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: blast broadcast (edit 59)' '-- COOP: skad3 wh_blast' $o $n

$o = @'
            news_manager.relocate_item(db.actor,"in","pf_skad_codes",1)
        end
    end
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
            news_manager.relocate_item(db.actor,"in","pf_skad_codes",1)
            if alife() and coop_net and coop_net.skad_wh then coop_net.skad_wh("rcpt") end -- COOP: skad3 wh_rcpt
        end
    end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWh 'pf_skad_warehouse.script: receipt notice broadcast (edit 59)' '-- COOP: skad3 wh_rcpt' $o $n

# 59.2: pf_skad_formation.script
$o = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105289)
        rt.dark=now+1100
        return
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105289)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105289, true) end -- COOP: skad3 form_fade
        rt.dark=now+1100
        return
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadForm 'pf_skad_formation.script: fade in broadcast (edit 59)' '-- COOP: skad3 form_fade' $o $n

$o = @'
        db.actor:set_actor_position(vector():set(629.10,-8.53,1378.05))
        db.actor:actor_look_at_point(vector():set(626.53,-7.36,1382.14))
        rt.forming=now
    else
        pf_skad_undercover.arrive(k.scene)
        level.remove_pp_effector(105289)
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        db.actor:set_actor_position(vector():set(629.10,-8.53,1378.05))
        db.actor:actor_look_at_point(vector():set(626.53,-7.36,1382.14))
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(629.10,-8.53,1378.05), vector():set(626.53,-7.36,1382.14)) end -- COOP: skad3 form_tp
        rt.forming=now
    else
        pf_skad_undercover.arrive(k.scene)
        level.remove_pp_effector(105289)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105289, false) end
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadForm 'pf_skad_formation.script: teleport and fade out broadcast (edit 59)' '-- COOP: skad3 form_tp' $o $n

$o = @'
        if elapsed>=1700 and not rt.extended then
            level.add_complex_effector("fade_in_out",105290)
            rt.extended=true
        end
        return
    end
    level.remove_pp_effector(105289)
    if rt.extended then level.remove_pp_effector(105290) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if elapsed>=1700 and not rt.extended then
            level.add_complex_effector("fade_in_out",105290)
            if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105290, true) end
            rt.extended=true
        end
        return
    end
    level.remove_pp_effector(105289)
    if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105289, false) end
    if rt.extended then
        level.remove_pp_effector(105290)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105290, false) end
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadForm 'pf_skad_formation.script: reveal fade broadcast (edit 59)' 'coop_net.skad_fade(105290, true)' $o $n

# 59.3: pf_skad_undercover.script
$o = @'
    db.actor:set_actor_position(pos)
    s.phase,s.deployed="walk",true
    db.actor:actor_look_at_point(vector():set(start[1].x,1.4,start[1].z))
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:set_actor_position(pos)
    s.phase,s.deployed="walk",true
    db.actor:actor_look_at_point(vector():set(start[1].x,1.4,start[1].z))
    if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(pos, vector():set(start[1].x,1.4,start[1].z)) end -- COOP: skad3 under_tp
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadUnder 'pf_skad_undercover.script: arrive teleport broadcast (edit 59)' '-- COOP: skad3 under_tp' $o $n

# 59.4: pf_skad_front.script
$o = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105295)
        rt.dark=now+1100
        return
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105295)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105295, true) end -- COOP: skad3 front_fade
        rt.dark=now+1100
        return
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFront 'pf_skad_front.script: fade in broadcast (edit 59)' '-- COOP: skad3 front_fade' $o $n

$o = @'
    db.actor:set_actor_position(vector():set(616.65,-5.135,1385.85))
    db.actor:set_actor_direction(2.60) -- Same arrival as Old Friend.
    level.remove_pp_effector(105295)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:set_actor_position(vector():set(616.65,-5.135,1385.85))
    db.actor:set_actor_direction(2.60) -- Same arrival as Old Friend.
    if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(616.65,-5.135,1385.85), nil, 2.60) end -- COOP: skad3 front_tp
    level.remove_pp_effector(105295)
    if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105295, false) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFront 'pf_skad_front.script: teleport and fade out broadcast (edit 59)' '-- COOP: skad3 front_tp' $o $n

# 59.5: pf_skad_march.script
$o = @'
        if not rt.dark then
            level.add_complex_effector("fade_in_out",105284)
            rt.dark=now+1100
        elseif now>=rt.dark then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if not rt.dark then
            level.add_complex_effector("fade_in_out",105284)
            if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105284, true) end -- COOP: skad3 march_fade
            rt.dark=now+1100
        elseif now>=rt.dark then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMarch 'pf_skad_march.script: fade in broadcast (edit 59)' '-- COOP: skad3 march_fade' $o $n

$o = @'
            a:set_actor_position(behind)
            a:set_actor_direction(seat.yaw)
            -- Power is an increment, consumed on the next physics update.
            -- God mode suspends those updates; do not queue a delayed drain.
            if not is_god_mode() then a.power=-a.power end
            level.remove_pp_effector(105284)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
            a:set_actor_position(behind)
            a:set_actor_direction(seat.yaw)
            if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(behind, nil, seat.yaw) end -- COOP: skad3 march_tp
            -- Power is an increment, consumed on the next physics update.
            -- God mode suspends those updates; do not queue a delayed drain.
            if not is_god_mode() then a.power=-a.power end
            level.remove_pp_effector(105284)
            if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105284, false) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMarch 'pf_skad_march.script: teleport and fade out broadcast (edit 59)' '-- COOP: skad3 march_tp' $o $n

# 59.6: pf_skad_rescue.script
$o = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105285)
        rt.dark=now+1100
        return
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105285)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105285, true) end -- COOP: skad3 rescue_fade
        rt.dark=now+1100
        return
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRescue 'pf_skad_rescue.script: fade in broadcast (edit 59)' '-- COOP: skad3 rescue_fade' $o $n

$o = @'
        a:set_actor_position(vector():set(384.87,0.05,936.55))
        a:set_actor_direction(2.948)
        s.rescue="report"
    else
        -- A clear patch on the cabin floor beside the reserved cot.
        a:set_actor_position(vector():set(616.65,-5.135,1385.85))
        a:set_actor_direction(2.60)
        pf_skad_sweep.finish_rescue()
        s.rescue="complete"
    end
    rt.dark=nil
    level.remove_pp_effector(105285)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        a:set_actor_position(vector():set(384.87,0.05,936.55))
        a:set_actor_direction(2.948)
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(384.87,0.05,936.55), nil, 2.948) end -- COOP: skad3 rescue_tp
        s.rescue="report"
    else
        -- A clear patch on the cabin floor beside the reserved cot.
        a:set_actor_position(vector():set(616.65,-5.135,1385.85))
        a:set_actor_direction(2.60)
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(616.65,-5.135,1385.85), nil, 2.60) end
        pf_skad_sweep.finish_rescue()
        s.rescue="complete"
    end
    rt.dark=nil
    level.remove_pp_effector(105285)
    if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105285, false) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRescue 'pf_skad_rescue.script: teleport and fade out broadcast (edit 59)' '-- COOP: skad3 rescue_tp' $o $n

# 59.7: pf_skad_friend.script
$o = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105286)
        rt.dark=now+1100
        runtime.next_at=now
        return
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105286)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105286, true) end -- COOP: skad3 friend_fade
        rt.dark=now+1100
        runtime.next_at=now
        return
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFriend 'pf_skad_friend.script: fade in broadcast (edit 59)' '-- COOP: skad3 friend_fade' $o $n

$o = @'
        a:set_actor_position(vector():set(-1251.60,-0.29,-79.10))
        a:set_actor_direction(0.13)
        s.phase="walk"
    else
        a:set_actor_position(vector():set(616.65,-5.135,1385.85))
        a:set_actor_direction(2.60)
        s.phase="report"
        runtime.friend_post=nil
    end
    level.remove_pp_effector(105286)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        a:set_actor_position(vector():set(-1251.60,-0.29,-79.10))
        a:set_actor_direction(0.13)
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(-1251.60,-0.29,-79.10), nil, 0.13) end -- COOP: skad3 friend_tp
        s.phase="walk"
    else
        a:set_actor_position(vector():set(616.65,-5.135,1385.85))
        a:set_actor_direction(2.60)
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(616.65,-5.135,1385.85), nil, 2.60) end
        s.phase="report"
        runtime.friend_post=nil
    end
    level.remove_pp_effector(105286)
    if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105286, false) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFriend 'pf_skad_friend.script: teleport and fade out broadcast (edit 59)' '-- COOP: skad3 friend_tp' $o $n

# 59.8: pf_skad_past.script
$o = @'
    if not rt.fade then
        level.add_complex_effector("fade_in_out",105287)
        rt.fade=now+1100
        return
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not rt.fade then
        level.add_complex_effector("fade_in_out",105287)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105287, true) end -- COOP: skad3 past_fade
        rt.fade=now+1100
        return
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadPast 'pf_skad_past.script: fade in broadcast (edit 59)' '-- COOP: skad3 past_fade' $o $n

$o = @'
        a:set_actor_position(vector():set(899.50,-7.60,1442.00))
        a:actor_look_at_point(vector():set(gate.x,gate.y+1.5,gate.z))
        s.phase="arrival"
    else
        a:set_actor_position(vector():set(625.49,-8.51,1386.60))
        a:actor_look_at_point(vector():set(624.65,-7.31,1388.31))
        s.phase="home"
    end
    level.remove_pp_effector(105287)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        a:set_actor_position(vector():set(899.50,-7.60,1442.00))
        a:actor_look_at_point(vector():set(gate.x,gate.y+1.5,gate.z))
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(899.50,-7.60,1442.00), vector():set(gate.x,gate.y+1.5,gate.z)) end -- COOP: skad3 past_tp
        s.phase="arrival"
    else
        a:set_actor_position(vector():set(625.49,-8.51,1386.60))
        a:actor_look_at_point(vector():set(624.65,-7.31,1388.31))
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(625.49,-8.51,1386.60), vector():set(624.65,-7.31,1388.31)) end
        s.phase="home"
    end
    level.remove_pp_effector(105287)
    if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105287, false) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadPast 'pf_skad_past.script: teleport and fade out broadcast (edit 59)' '-- COOP: skad3 past_tp' $o $n

# 59.9: pf_skad_walk.script
$o = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105288)
        rt.dark=now+1100
        return
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if not rt.dark then
        level.add_complex_effector("fade_in_out",105288)
        if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105288, true) end -- COOP: skad3 walk_fade
        rt.dark=now+1100
        return
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: fade in broadcast (edit 59)' '-- COOP: skad3 walk_fade' $o $n

$o = @'
        a:set_actor_position(pos)
        a:actor_look_at_point(vector():set(route[1].x,route[1].y+1.5,route[1].z))
        s.phase,s.line,s.left="trail",1,2000
    else
        if s.back then
            a:set_actor_position(vector():set(609.07,-5.13,1376.65))
            a:actor_look_at_point(vector():set(609.02,-3.76,1374.89))
        end
        s.phase="pay"
        runtime.walk_posts=nil
        rt.slots={}
    end
    level.remove_pp_effector(105288)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        a:set_actor_position(pos)
        a:actor_look_at_point(vector():set(route[1].x,route[1].y+1.5,route[1].z))
        if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(pos, vector():set(route[1].x,route[1].y+1.5,route[1].z)) end -- COOP: skad3 walk_tp
        s.phase,s.line,s.left="trail",1,2000
    else
        if s.back then
            a:set_actor_position(vector():set(609.07,-5.13,1376.65))
            a:actor_look_at_point(vector():set(609.02,-3.76,1374.89))
            if alife() and coop_net and coop_net.skad_tp_all then coop_net.skad_tp_all(vector():set(609.07,-5.13,1376.65), vector():set(609.02,-3.76,1374.89)) end
        end
        s.phase="pay"
        runtime.walk_posts=nil
        rt.slots={}
    end
    level.remove_pp_effector(105288)
    if alife() and coop_net and coop_net.skad_fade then coop_net.skad_fade(105288, false) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: teleport and fade out broadcast (edit 59)' '-- COOP: skad3 walk_tp' $o $n

# --- Edit 60: Skadovsk Phase 2b FX, room door, radio & shareable reward sync ---
$skadComms = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_comms.script'
$skadScore = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_score.script'
$skadRoom  = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_room.script'
$skadRadio = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_radio.script'
$skadKit   = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_kit.script'
$skadSweep = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_sweep.script'
$skadRomka = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_romka.script'
$skadTower = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_tower.script'
$skadOrd   = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_orders.script'
$skadFind  = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_finders.script'
$skadPatr  = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_patrol.script'

# 60.1: pf_skad_comms.script
$o = @'
function reset()
    if rt and rt.sound and rt.sound:playing() then rt.sound:stop() end
    rt=nil
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function reset()
    if rt and rt.sound and rt.sound:playing() then rt.sound:stop() end
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("vstop") end -- COOP: skad4 comms_vstop
    rt=nil
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadComms 'pf_skad_comms.script: voice stop broadcast (edit 60)' '-- COOP: skad4 comms_vstop' $o $n

$o = @'
        snd.volume=.97
        rt.sound=snd
    end
    rt.until_at=now+voices[n][2]
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        snd.volume=.97
        rt.sound=snd
    end
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("v", tostring(n)) end -- COOP: skad4 comms_voice
    rt.until_at=now+voices[n][2]
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadComms 'pf_skad_comms.script: voice play broadcast (edit 60)' '-- COOP: skad4 comms_voice' $o $n

$o = @'
    db.actor:give_game_news(tr("pf_skad_intercept_"..row[2]),tr("pf_skad_intercept_"..(air.sent+1)),
        row[3],0,5800,0)
    air.sent=air.sent+1
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_game_news(tr("pf_skad_intercept_"..row[2]),tr("pf_skad_intercept_"..(air.sent+1)),
        row[3],0,5800,0)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n", string.format("%s;%s;%s;5800", "pf_skad_intercept_"..row[2], "pf_skad_intercept_"..(air.sent+1), row[3])) end -- COOP: skad4 comms_n
    air.sent=air.sent+1
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadComms 'pf_skad_comms.script: intercept news broadcast (edit 60)' '-- COOP: skad4 comms_n' $o $n

# 60.2: pf_skad_score.script
$o = @'
local function clear()
    if not rt then return end
    stop(rt.sound)
    stop(rt.tail)
    if rt.duck then pf_copyright_music.clear_level_duck(key) end
    rt=nil
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function clear()
    if not rt then return end
    stop(rt.sound)
    stop(rt.tail)
    if rt.duck then pf_copyright_music.clear_level_duck(key) end
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("sc", "0;0;0") end -- COOP: skad4 score_clear
    rt=nil
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadScore 'pf_skad_score.script: clear broadcast (edit 60)' '-- COOP: skad4 score_clear' $o $n

$o = @'
    if lengths[track]-rt.boundary<100 then rt.boundary=lengths[track] end
    return true
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if lengths[track]-rt.boundary<100 then rt.boundary=lengths[track] end
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("sc", string.format("%d;%d;%.4f", track, second, rt.gain or 0.3)) end -- COOP: skad4 score_enter
    return true
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadScore 'pf_skad_score.script: enter broadcast (edit 60)' '-- COOP: skad4 score_enter' $o $n

$o = @'
    rt.mix_at=now+200
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if alife() and coop_net and coop_net.skad_fx and math.abs(rt.gain-(rt.net_gain or -1))>0.02 then rt.net_gain=rt.gain; coop_net.skad_fx("scgain", string.format("%.4f", rt.gain)) end -- COOP: skad4 score_gain
    rt.mix_at=now+200
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadScore 'pf_skad_score.script: throttled gain broadcast (edit 60)' '-- COOP: skad4 score_gain' $o $n

# 60.3: pf_skad_room.script
$o = @'
    level.add_pp_effector("black.ppe",105292,false)
    level.remove_pp_effector(105292)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    level.add_pp_effector("black.ppe",105292,false)
    level.remove_pp_effector(105292)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("blow") end -- COOP: skad4 room_blow
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRoom 'pf_skad_room.script: head blow broadcast (edit 60)' '-- COOP: skad4 room_blow' $o $n

$o = @'
local function door_tip(o,s)
    if not (s.sentry_dead or s.codes_taken) then o:set_tip_text("pf_skad_room_locked") return end
    o:set_tip_text(s.door_open and "pf_skad_room_close" or "pf_skad_room_open")
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function door_tip(o,s)
    if alife() and coop_net and coop_net.skad_room then coop_net.skad_room(o:id(), s.door_open, s.sentry_dead or s.codes_taken) end -- COOP: skad4 room_door_tip
    if not (s.sentry_dead or s.codes_taken) then o:set_tip_text("pf_skad_room_locked") return end
    o:set_tip_text(s.door_open and "pf_skad_room_close" or "pf_skad_room_open")
end

function coop_toggle_door(o)
    local s=current()
    if not s or not o or not (s.sentry_dead or s.codes_taken) then return end
    local binder=o:binded_object()
    if binder and prepare(binder,s) then
        s.door_open=not s.door_open
        binder.last=time_global()
        moving=binder
        door_tip(o,s)
    end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRoom 'pf_skad_room.script: door tip sync and toggle helper (edit 60)' '-- COOP: skad4 room_door_tip' $o $n

$o = @'
function pf_skad_fixture:update(delta)
    object_binder.update(self,delta)
    if self.sec==door then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function pf_skad_fixture:update(delta)
    object_binder.update(self,delta)
    if alife() == nil then -- COOP: skad4 room_client_update
        if self.sec==door then
            local st=coop_net and coop_net.skad_room_state and coop_net.skad_room_state[self.object:id()]
            if st then
                if not st.unlocked then
                    self.object:set_tip_text("pf_skad_room_locked")
                else
                    self.object:set_tip_text(st.open and "pf_skad_room_close" or "pf_skad_room_open")
                end
                local ph=self.object:get_physics_object()
                if ph then ph:stop_anim(); ph:anim_time_set(st.open and opened or 0) end
            end
        end
        return
    end
    if self.sec==door then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRoom 'pf_skad_room.script: client door update (edit 60)' '-- COOP: skad4 room_client_update' $o $n

$o = @'
function pf_skad_fixture:use_callback(o,who)
    if not db.actor or not who or who:id()~=db.actor:id() or not who:alive() then return end
    local s=current()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function pf_skad_fixture:use_callback(o,who)
    if not db.actor or not who or who:id()~=db.actor:id() or not who:alive() then return end
    if not alife() then if self.sec==door and coop_net and coop_net.send_host then coop_net.send_host("skadroom_use", tostring(self.object:id())) end return end -- COOP: skad4 room_client_use
    local s=current()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRoom 'pf_skad_room.script: client door use request (edit 60)' '-- COOP: skad4 room_client_use' $o $n

# 60.4: pf_skad_radio.script
$o = @'
local impl = {}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local active_binders = {} -- COOP: skad4 radio_local_binders
local impl = {}
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRadio 'pf_skad_radio.script: local active_binders (edit 60)' '-- COOP: skad4 radio_local_binders' $o $n

$o = @'
function impl.play_next_track(self)
	local track_id = impl.playlist_index(self)
	self.current_track = track_id
	self.phase = "track"
	self.silence_deadline_ms = 0
	impl.play_sound(self, self.tracks[track_id].sound)
	impl.update_tip(self)
end

function impl.begin_silence(self, now)
	impl.stop_sound(self)
	self.current_track = 0
	self.phase = "silence"
	self.silence_deadline_ms = now + settings.silence_ms
	impl.update_tip(self)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function impl.play_next_track(self)
	local track_id = impl.playlist_index(self)
	self.current_track = track_id
	self.phase = "track"
	self.silence_deadline_ms = 0
	impl.play_sound(self, self.tracks[track_id].sound)
	impl.update_tip(self)
	if alife() and coop_net and coop_net.skad_radio then coop_net.skad_radio(self.object:id(), self.powered, self.tracks == gothic, self.current_track or 0) end -- COOP: skad4 radio_bcast_track
end

function impl.begin_silence(self, now)
	impl.stop_sound(self)
	self.current_track = 0
	self.phase = "silence"
	self.silence_deadline_ms = now + settings.silence_ms
	impl.update_tip(self)
	if alife() and coop_net and coop_net.skad_radio then coop_net.skad_radio(self.object:id(), self.powered, self.tracks == gothic, self.current_track or 0) end -- COOP: skad4 radio_bcast_silence
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRadio 'pf_skad_radio.script: broadcast on track/silence (edit 60)' '-- COOP: skad4 radio_bcast_track' $o $n

$o = @'
function impl.enter_off_state(self)
	impl.stop_sound(self)
	self.current_track = 0
	self.phase = "off"
	self.silence_deadline_ms = 0
	impl.update_tip(self)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function impl.enter_off_state(self)
	impl.stop_sound(self)
	self.current_track = 0
	self.phase = "off"
	self.silence_deadline_ms = 0
	impl.update_tip(self)
	if alife() and coop_net and coop_net.skad_radio then coop_net.skad_radio(self.object:id(), self.powered, self.tracks == gothic, self.current_track or 0) end -- COOP: skad4 radio_bcast_off
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRadio 'pf_skad_radio.script: broadcast on off (edit 60)' '-- COOP: skad4 radio_bcast_off' $o $n

$o = @'
	impl.ensure_fixed(self)
	impl.update_tip(self)
	return true
end

function pf_skad_radio_binder:net_destroy()
	impl.clear_music_duck(self)
	impl.stop_sound(self)
	self.object:set_callback(callback.use_object, nil)
	object_binder.net_destroy(self)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	impl.ensure_fixed(self)
	impl.update_tip(self)
	active_binders[self.object:id()] = self
	if not alife() and coop_net and coop_net.send_host then coop_net.send_host("skadradio_req", tostring(self.object:id())) end -- COOP: skad4 radio_req
	return true
end

function coop_broadcast(id)
	local b = active_binders and active_binders[id]
	if b and alife() and coop_net and coop_net.skad_radio then
		coop_net.skad_radio(id, b.powered, b.tracks == gothic, b.current_track or 0)
	end
end

function coop_toggle(id)
	local b = active_binders and active_binders[id]
	if b and alife() then b:use_callback(b.object, db.actor) end
end

function coop_apply(id, powered, is_gothic, track_id)
	local b = active_binders and active_binders[id]
	if not b or alife() ~= nil then return end
	b.powered = powered
	b.tracks = is_gothic and gothic or tracks
	b.current_track = track_id or 0
	if not powered then
		b.phase = "off"
	elseif b.current_track > 0 then
		b.phase = "track"
	else
		b.phase = "silence"
	end
	if not powered or b.current_track == 0 then
		impl.stop_sound(b)
	elseif b.tracks[b.current_track] then
		impl.play_sound(b, b.tracks[b.current_track].sound)
	end
	impl.update_tip(b)
end

function pf_skad_radio_binder:net_destroy()
	if active_binders then active_binders[self.object:id()] = nil end
	impl.clear_music_duck(self)
	impl.stop_sound(self)
	self.object:set_callback(callback.use_object, nil)
	object_binder.net_destroy(self)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRadio 'pf_skad_radio.script: active_binders and client req (edit 60)' '-- COOP: skad4 radio_req' $o $n

$o = @'
function pf_skad_radio_binder:update(delta)
	object_binder.update(self, delta)
	if not self.physics_fixed then impl.ensure_fixed(self) end

	local now = time_global()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function pf_skad_radio_binder:update(delta)
	object_binder.update(self, delta)
	if not self.physics_fixed then impl.ensure_fixed(self) end
	if alife() == nil then return end -- COOP: skad4 radio_client_idle

	local now = time_global()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRadio 'pf_skad_radio.script: client update idle (edit 60)' '-- COOP: skad4 radio_client_idle' $o $n

$o = @'
function pf_skad_radio_binder:use_callback(object, who)
	self.powered = not self.powered
	local now = time_global()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function pf_skad_radio_binder:use_callback(object, who)
	if not alife() then if not who or not db.actor or who:id() ~= db.actor:id() or not who:alive() then return end; if coop_net and coop_net.send_host then coop_net.send_host("skadradio_use", tostring(self.object:id())) end return end -- COOP: skad4 radio_client_use
	self.powered = not self.powered
	local now = time_global()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRadio 'pf_skad_radio.script: client use request (edit 60)' '-- COOP: skad4 radio_client_use' $o $n

# 60.5: Shareable rewards
$o = @'
    news_manager.relocate_item(db.actor,"in",f.art_section,1)
    return f.art_reward
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    news_manager.relocate_item(db.actor,"in",f.art_section,1)
    if alife() and coop_net and coop_net.skad_reward_item then coop_net.skad_reward_item(f.art_section) end -- COOP: skad4 kit_camp_reward
    return f.art_reward
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadKit 'pf_skad_kit.script: camp artifact reward sync (edit 60)' '-- COOP: skad4 kit_camp_reward' $o $n

$o = @'
    a:give_money(20000)
    f.paid,f.paying=true,nil
    news_manager.relocate_money(a,"in",20000)
    return true
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    a:give_money(20000)
    f.paid,f.paying=true,nil
    news_manager.relocate_money(a,"in",20000)
    if alife() and coop_net then if coop_net.skad_reward_item then coop_net.skad_reward_item("wpn_skad_w1300") end; if coop_net.skad_reward_ammo then coop_net.skad_reward_ammo("ammo_12x70_buck", 80) end; if coop_net.skad_reward_money then coop_net.skad_reward_money(20000) end end -- COOP: skad4 kit_pay_reward
    return true
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadKit 'pf_skad_kit.script: finish_payment reward sync (edit 60)' '-- COOP: skad4 kit_pay_reward' $o $n

$o = @'
    news_manager.relocate_item(actor,"in",scope,1)
    news_manager.relocate_money(actor,"in",5000)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    news_manager.relocate_item(actor,"in",scope,1)
    news_manager.relocate_money(actor,"in",5000)
    if alife() and coop_net then if coop_net.skad_reward_item then coop_net.skad_reward_item(scope) end; if coop_net.skad_reward_money then coop_net.skad_reward_money(5000) end end -- COOP: skad4 sweep_finish_reward
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: finish_report reward sync (edit 60)' '-- COOP: skad4 sweep_finish_reward' $o $n

$o = @'
        actor:give_money(sum)
        news_manager.relocate_money(actor,"in",sum)
    else
        local section="wpn_skad_vss"
        local sim=alife(); if not sim then return end -- COOP: skad1 claim_reward
        local item=sim:create(section,actor:position(),actor:level_vertex_id(),actor:game_vertex_id(),actor:id())
        if not item then return end
        xr_logic.pstor_store(actor,weapon_choice,2)
        news_manager.relocate_item(actor,"in",section,1)
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        actor:give_money(sum)
        news_manager.relocate_money(actor,"in",sum)
        if alife() and coop_net and coop_net.skad_reward_money then coop_net.skad_reward_money(sum) end -- COOP: skad4 sweep_claim_cash
    else
        local section="wpn_skad_vss"
        local sim=alife(); if not sim then return end -- COOP: skad1 claim_reward
        local item=sim:create(section,actor:position(),actor:level_vertex_id(),actor:game_vertex_id(),actor:id())
        if not item then return end
        xr_logic.pstor_store(actor,weapon_choice,2)
        news_manager.relocate_item(actor,"in",section,1)
        if alife() and coop_net and coop_net.skad_reward_item then coop_net.skad_reward_item(section) end -- COOP: skad4 sweep_claim_item
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: claim_reward sync (edit 60)' '-- COOP: skad4 sweep_claim_cash' $o $n

$o = @'
    s.reward,s.phase=section,receipt
    news_manager.relocate_item(a,"in",section,1)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    s.reward,s.phase=section,receipt
    news_manager.relocate_item(a,"in",section,1)
    if alife() and coop_net and coop_net.skad_reward_item then coop_net.skad_reward_item(section) end -- COOP: skad4 romka_reward
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRomka 'pf_skad_romka.script: reward sync (edit 60)' '-- COOP: skad4 romka_reward' $o $n

$o = @'
    s.phase="done"
    news_manager.relocate_item(a,"in",s.ammo,300)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    s.phase="done"
    news_manager.relocate_item(a,"in",s.ammo,300)
    if alife() and coop_net and coop_net.skad_reward_ammo then coop_net.skad_reward_ammo(s.ammo, 300) end -- COOP: skad4 tower_reward
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: ammo reward sync (edit 60)' '-- COOP: skad4 tower_reward' $o $n

$o = @'
    s.phase="done"
    news_manager.relocate_item(a,"in",s.ammo,s.total)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    s.phase="done"
    news_manager.relocate_item(a,"in",s.ammo,s.total)
    if alife() and coop_net and coop_net.skad_reward_ammo then coop_net.skad_reward_ammo(s.ammo, s.total) end -- COOP: skad4 walk_reward
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: ammo reward sync (edit 60)' '-- COOP: skad4 walk_reward' $o $n

$o = @'
        root().pf_skad_orders={gift=true}
        news_manager.relocate_item(db.actor,"in","af_medusa",1)
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        root().pf_skad_orders={gift=true}
        news_manager.relocate_item(db.actor,"in","af_medusa",1)
        if alife() and coop_net and coop_net.skad_reward_item then coop_net.skad_reward_item("af_medusa") end -- COOP: skad4 orders_medusa
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadOrd 'pf_skad_orders.script: medusa reward sync (edit 60)' '-- COOP: skad4 orders_medusa' $o $n

$o = @'
                a:give_money(6000)
                tell(game.translate_string("jup_b6_scientist_novikov"),"signal","ui_inGame2_Novikov")
                news_manager.relocate_money(a,"in",6000)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
                a:give_money(6000)
                tell(game.translate_string("jup_b6_scientist_novikov"),"signal","ui_inGame2_Novikov")
                news_manager.relocate_money(a,"in",6000)
                if alife() and coop_net and coop_net.skad_reward_money then coop_net.skad_reward_money(6000) end -- COOP: skad4 finders_reward
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFind 'pf_skad_finders.script: money reward sync (edit 60)' '-- COOP: skad4 finders_reward' $o $n

$o = @'
    a:give_money(order.pay)
    news_manager.relocate_money(a,"in",order.pay)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    a:give_money(order.pay)
    news_manager.relocate_money(a,"in",order.pay)
    if alife() and coop_net and coop_net.skad_reward_money then coop_net.skad_reward_money(order.pay) end -- COOP: skad4 patrol_reward
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadPatr 'pf_skad_patrol.script: money reward sync (edit 60)' '-- COOP: skad4 patrol_reward' $o $n

# --- Edit 64: Skadovsk lamps and radio are created in coop (the players are not in the A-Life registry) ---
$skadProps  = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_props.script'
$o = @'
    if (a.x-620)^2+(a.z-1381)^2>150^2 then return end
    local sim = alife()
    if not sim or not sim:object(db.actor:id(),true) then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    -- COOP: skad7 props_players (the players are not in the A-Life registry, the old check never passed; any player near the hold counts)
    local near = (a.x-620)^2+(a.z-1381)^2<=150^2
    if not near and coop_actor and coop_actor.any_player_near_xz then near = coop_actor.any_player_near_xz(620,1381,150^2) end
    if not near then return end
    local sim = alife()
    if not sim or not sim:actor() then return end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadProps 'pf_skad_props.script: lamps and radio in coop (edit 64)' '-- COOP: skad7 props_players' $o $n

# --- Edit 65: the Skadovsk PDA messages of the NPCs go to every player ---
$skadMuster = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts\pf_skad_muster.script'
$o = @'
    db.actor:give_game_news(tr("pf_skad_skull_name"),tr("pf_skad_assault_"..which),
        "ui_inGame2_Dolg_4",0,5800,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_game_news(tr("pf_skad_skull_name"),tr("pf_skad_assault_"..which),
        "ui_inGame2_Dolg_4",0,5800,0)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n","pf_skad_skull_name;pf_skad_assault_"..which..";ui_inGame2_Dolg_4;5800") end -- COOP: skad7 news_front
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFront 'pf_skad_front.script: PDA message for every player (edit 65)' '-- COOP: skad7 news_front' $o $n

$o = @'
    db.actor:give_game_news(tr("pf_skad_"..(sender or "gunko").."_name"),
        tr("pf_skad_"..key),"ui_inGame2_Dolg_2",0,7000,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_game_news(tr("pf_skad_"..(sender or "gunko").."_name"),
        tr("pf_skad_"..key),"ui_inGame2_Dolg_2",0,7000,0)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n","pf_skad_"..(sender or "gunko").."_name;pf_skad_"..key..";ui_inGame2_Dolg_2;7000") end -- COOP: skad7 news_march
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMarch 'pf_skad_march.script: PDA message for every player (edit 65)' '-- COOP: skad7 news_march' $o $n

$o = @'
    db.actor:give_game_news(tr("pf_skad_"..who.."_name"),tr(key),
        who=="medvedev" and "ui_inGame2_Freedom_2" or "ui_inGame2_Dolg_4",0,5800,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_game_news(tr("pf_skad_"..who.."_name"),tr(key),
        who=="medvedev" and "ui_inGame2_Freedom_2" or "ui_inGame2_Dolg_4",0,5800,0)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n","pf_skad_"..who.."_name;"..key..";"..(who=="medvedev" and "ui_inGame2_Freedom_2" or "ui_inGame2_Dolg_4")..";5800") end -- COOP: skad7 news_muster
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadMuster 'pf_skad_muster.script: PDA message for every player (edit 65)' '-- COOP: skad7 news_muster' $o $n

$o = @'
        db.actor:give_game_news(game.translate_string("pf_skad_kurenkov_name"),
            game.translate_string("pf_skad_past_farewell"),"ui_inGame2_Dolg_2",0,6500,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        db.actor:give_game_news(game.translate_string("pf_skad_kurenkov_name"),
            game.translate_string("pf_skad_past_farewell"),"ui_inGame2_Dolg_2",0,6500,0)
        if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n","pf_skad_kurenkov_name;pf_skad_past_farewell;ui_inGame2_Dolg_2;6500") end -- COOP: skad7 news_past
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadPast 'pf_skad_past.script: PDA message for every player (edit 65)' '-- COOP: skad7 news_past' $o $n

$o = @'
    db.actor:give_game_news(tr("pf_skad_ryleev_name"),tr("pf_skad_call_"..s.call),
        "ui_inGame2_Dolg_2",0,7000,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_game_news(tr("pf_skad_ryleev_name"),tr("pf_skad_call_"..s.call),
        "ui_inGame2_Dolg_2",0,7000,0)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n","pf_skad_ryleev_name;pf_skad_call_"..s.call..";ui_inGame2_Dolg_2;7000") end -- COOP: skad7 news_rescue
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRescue 'pf_skad_rescue.script: PDA message for every player (edit 65)' '-- COOP: skad7 news_rescue' $o $n

$o = @'
    db.actor:give_game_news(tr(name.."_name"),tr(prefix..key),"ui_inGame2_"..icon,0,6500,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_game_news(tr(name.."_name"),tr(prefix..key),"ui_inGame2_"..icon,0,6500,0)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n",name.."_name;"..prefix..key..";ui_inGame2_"..icon..";6500") end -- COOP: skad7 news_walk
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: PDA message for every player (edit 65)' '-- COOP: skad7 news_walk' $o $n

$o = @'
                tell(game.translate_string("jup_b6_scientist_novikov"),"signal","ui_inGame2_Novikov")
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
                tell(game.translate_string("jup_b6_scientist_novikov"),"signal","ui_inGame2_Novikov")
                if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx("n","jup_b6_scientist_novikov;pf_skad_tri_signal;ui_inGame2_Novikov;6200") end -- COOP: skad7 news_novikov
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFind 'pf_skad_finders.script: PDA message for every player (edit 65)' '-- COOP: skad7 news_novikov' $o $n

# --- Edit 66: the attic scene with the controller: message, slow motion, focus sounds and shots for the clients ---
$o = @'
local rt

local function progress()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local rt

-- COOP: skad7 loft_helper (the clients get the same scene: coop_net.script)
local function coop_fx(cmd,arg)
    if alife() and coop_net and coop_net.skad_fx then coop_net.skad_fx(cmd,arg) end
end

local function progress()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: sender of the scene effects (edit 66)' '-- COOP: skad7 loft_helper' $o $n

$o = @'
    snd.frequency=pitch/math.max(0.001,rt.slow)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    snd.frequency=pitch/math.max(0.001,rt.slow)
    coop_fx("lf",path..";"..pitch) -- COOP: skad7 loft_focus
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: focus sound (edit 66)' '-- COOP: skad7 loft_focus' $o $n

$o = @'
    level.hide_indicators() -- COOP: skad5 loft_hud_off
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    level.hide_indicators() -- COOP: skad5 loft_hud_off
    rt.coop_hb=0 coop_fx("ls","0.2") -- COOP: skad7 loft_slow
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: slow motion starts (edit 66)' '-- COOP: skad7 loft_slow' $o $n

$o = @'
local function finish_slow_motion()
    restore_time()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function finish_slow_motion()
    if rt.coop_hb then rt.coop_hb=nil coop_fx("le") end -- COOP: skad7 loft_end
    restore_time()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: scene effects end (edit 66)' '-- COOP: skad7 loft_end' $o $n

$o = @'
    if rt and rt.normal then pcall(restore_time) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if rt and rt.coop_hb then pcall(coop_fx,"le") end -- COOP: skad7 loft_reset
    if rt and rt.normal then pcall(restore_time) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: scene effects end on reset (edit 66)' '-- COOP: skad7 loft_reset' $o $n

$o = @'
    rt.sounds[#rt.sounds+1]=snd
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    rt.sounds[#rt.sounds+1]=snd
    coop_fx("l3",string.format("%s;%.2f;%.2f;%.2f;%d;%d",path,point.x,point.y,point.z,near,far)) -- COOP: skad7 loft_spatial
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: shots of the scene (edit 66)' '-- COOP: skad7 loft_spatial' $o $n

$o = @'
    if s.phase=="return" then rt.clear_at=now+4000 end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    -- COOP: skad7 loft_state (repeated while the scene lasts: a lost message or a late player does not matter)
    if (rt.normal or rt.weapons_hidden) and now>=(rt.coop_hb or 0) then
        rt.coop_hb=now+200
        coop_fx("ls",rt.normal and "0.2" or "1")
    end
    if s.phase=="return" then rt.clear_at=now+4000 end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: repeat the state of the scene (edit 66)' '-- COOP: skad7 loft_state' $o $n

$o = @'
    db.actor:give_game_news(game.translate_string("pf_skad_"..sender.."_name"),
        game.translate_string("pf_skad_"..key),"ui_inGame2_Dolg_2",0,7000,0)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_game_news(game.translate_string("pf_skad_"..sender.."_name"),
        game.translate_string("pf_skad_"..key),"ui_inGame2_Dolg_2",0,7000,0)
    coop_fx("n","pf_skad_"..sender.."_name;pf_skad_"..key..";ui_inGame2_Dolg_2;7000") -- COOP: skad7 news_loft
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadLoft 'pf_skad_loft.script: PDA message for every player (edit 66)' '-- COOP: skad7 news_loft' $o $n

$o = @'
    if not on_approach(p,post.pos) or not slot or not actor:alive() or actor:is_talking()
        or actor:IsInCar() or level.main_input_receiver() then return now+60 end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local mine = who:id()==actor:id() -- COOP: talk20 gate_wait (the window/car of the host does not block the other players)
    if not on_approach(p,post.pos) or not slot or not actor:alive()
        or (mine and (actor:is_talking() or actor:IsInCar() or level.main_input_receiver())) then return now+60 end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: Kabanov: host conditions only when the host is noticed (edit 67)' '-- COOP: talk20 gate_wait' $o $n

$o = @'
    if coop_talk and coop_talk.npc_starts then coop_talk.npc_starts(10,who) end -- COOP: skad5 gate_group
    actor:run_talk_dialog(npc,true)
    if not npc:is_talking() then release() end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    -- COOP: skad5 gate_group (npc_talk_to sets the group itself when the noticed player is the host)
    if coop_talk and coop_talk.npc_talk_to and coop_talk.npc_talk_to(10,who,npc) then -- COOP: talk20 gate_remote
        scene.remote = true
    else
        actor:run_talk_dialog(npc,true)
    end
    if not npc:is_talking() then
        local remote = scene.remote
        release()
        if remote then return now+1500 end
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: Kabanov: the noticed player leads the dialog (edit 67)' '-- COOP: talk20 gate_remote' $o $n

$o = @'
        if scene.slot~=slot or not npc or not npc:is_talking() or not actor:is_talking() then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if scene.slot~=slot or not npc or not npc:is_talking() or (not scene.remote and not actor:is_talking()) then -- COOP: talk20 gate_hold
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadGate 'pf_skad_gate.script: Kabanov: the scene of another player does not need the window of the host (edit 67)' '-- COOP: talk20 gate_hold' $o $n

$o = @'
local function medicine_bundle()
    if medicine_stage()~=1 or not can_talk_starokon() then return end
    local left={drug_coagulant=5,medkit_scientic=2}
    local bundle={}
    db.actor:iterate_inventory(function(_,item)
        local sec=item:section()
        if left[sec] and left[sec]>0 then
            bundle[#bundle+1]=item
            left[sec]=left[sec]-1
        end
    end,db.actor)
    if left.drug_coagulant==0 and left.medkit_scientic==0 then return bundle end
end

function has_medicine() return medicine_bundle()~=nil end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function talkers(npc,radius) -- COOP: items13 the living players (the host first), with npc only those near it
    if coop_talk and coop_talk.players_near then return coop_talk.players_near(npc,radius) end
    return {db.actor}
end

local function talk_npc(first,second) -- COOP: items13
    if first and second then return dialogs.who_is_npc(first,second) end
end

local function medicine_bundle(npc) -- COOP: items13 medicine_all
    if medicine_stage()~=1 or not can_talk_starokon() then return end
    local left={drug_coagulant=5,medkit_scientic=2}
    local bundle={}
    for _,pl in ipairs(talkers(npc,5)) do
        pl:iterate_inventory(function(_,item)
            local sec=item:section()
            if left[sec] and left[sec]>0 then
                bundle[#bundle+1]={owner=pl,item=item}
                left[sec]=left[sec]-1
            end
        end,pl)
    end
    if left.drug_coagulant==0 and left.medkit_scientic==0 then return bundle end
end

function has_medicine(first,second) return medicine_bundle(talk_npc(first,second))~=nil end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: Starokon: medicine from all players near him (edit 68)' '-- COOP: items13 medicine_all' $o $n

$o = @'
    local bundle=medicine_bundle()
    if not bundle then return end
    xr_logic.pstor_store(db.actor,medicine,2)
    for _,item in ipairs(bundle) do db.actor:transfer_item(item,npc) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local bundle=medicine_bundle(npc)
    if not bundle then return end
    xr_logic.pstor_store(db.actor,medicine,2)
    for _,e in ipairs(bundle) do e.owner:transfer_item(e.item,npc) end -- COOP: items13 medicine_give
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: Starokon: hand over from the owners (edit 68)' '-- COOP: items13 medicine_give' $o $n

$o = @'
local function armor_pair()
    if not asking_for_armor() then return end
    local actor,spares=db.actor,{}
    local worn=actor:item_in_slot(6)
    actor:iterate_inventory(function(_,item)
        if is_kotov_armor(item:section()) and (not worn or worn:id()~=item:id()) then
            spares[#spares+1]=item
        end
    end,actor)
    if #spares<2 then return end
    table.sort(spares,function(a,b)
        if a:condition()==b:condition() then return a:id()<b:id() end
        return a:condition()<b:condition()
    end)
    return spares[1],spares[2]
end

function has_armor() return armor_pair()~=nil end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function armor_pair(npc) -- COOP: items13 armor_all
    if not asking_for_armor() then return end
    local spares={}
    for _,pl in ipairs(talkers(npc,4)) do
        local worn=pl:item_in_slot(7) -- COOP: items13 (7 = the outfit slot; 6 is the bolt)
        pl:iterate_inventory(function(_,item)
            if is_kotov_armor(item:section()) and (not worn or worn:id()~=item:id()) then
                spares[#spares+1]={owner=pl,item=item}
            end
        end,pl)
    end
    if #spares<2 then return end
    table.sort(spares,function(a,b)
        if a.item:condition()==b.item:condition() then return a.item:id()<b.item:id() end
        return a.item:condition()<b.item:condition()
    end)
    return spares[1],spares[2]
end

function has_armor(first,second) return armor_pair(talk_npc(first,second))~=nil end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: Kotov: two spare suits from all players near him, never the worn one (edit 68)' '-- COOP: items13 armor_all' $o $n

$o = @'
    local a,b=armor_pair()
    if not b then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local a,b=armor_pair(npc) -- COOP: items13 armor_give
    if not b then return end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: Kotov: hand over from the owners (edit 68)' '-- COOP: items13 armor_give' $o $n

$o = @'
    db.actor:transfer_item(a,npc)
    db.actor:transfer_item(b,npc)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    a.owner:transfer_item(a.item,npc) -- COOP: items13 armor_move
    b.owner:transfer_item(b.item,npc)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: Kotov: transfer from the owners (edit 68)' '-- COOP: items13 armor_move' $o $n

$o = @'
function can_ask_romka() return knows_romka() and romka_job() end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function can_ask_romka() return knows_romka() and romka_job() end
function coop_romka_story() return romka_job() or pf_skad_romka.return_topic()~=nil end -- COOP: talk23 romka_story
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadSweep 'pf_skad_sweep.script: Romka: a story NPC while his special line is open (edit 68)' '-- COOP: talk23 romka_story' $o $n

$o = @'
function topic(sec)
    if sec==home then return pf_skad_tower.topic() end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function record_owner() -- COOP: items13 pda_owner: the living player who carries the PDA (the host first)
    local o=coop_talk and coop_talk.carrier and coop_talk.carrier(item)
    if o then return o end
    if db.actor:object(item) then return db.actor end
end

function topic(sec) -- COOP: items13 pda_topic
    if sec==home then return pf_skad_tower.topic() end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFriend 'pf_skad_friend.script: PDA of the Flame: any player may carry it (topic) (edit 69)' '-- COOP: items13 pda_topic' $o $n

$o = @'
        if s.phase=="bring" and db.actor:object(item) then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if s.phase=="bring" and record_owner() then -- COOP: items13 pda_line
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFriend 'pf_skad_friend.script: PDA of the Flame: the line of the field man (edit 69)' '-- COOP: items13 pda_line' $o $n

$o = @'
    local pda=db.actor:object(item)
    if not pda or not npc or npc:section()~=field then return end
    -- If the window is closed here, resume with the PDA already handed over.
    s.phase="read"
    db.actor:transfer_item(pda,npc)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local owner=record_owner() -- COOP: items13 pda_give
    local pda=owner and owner:object(item)
    if not pda or not npc or npc:section()~=field then return end
    -- If the window is closed here, resume with the PDA already handed over.
    s.phase="read"
    owner:transfer_item(pda,npc)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFriend 'pf_skad_friend.script: PDA of the Flame: hand over from the owner (edit 69)' '-- COOP: items13 pda_give' $o $n

$o = @'
    if actor:object(item) then s.phase="bring";return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if record_owner() then s.phase="bring";return end -- COOP: items13 pda_any
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadFriend 'pf_skad_friend.script: PDA of the Flame: the stage sees the pickup of any player (edit 69)' '-- COOP: items13 pda_any' $o $n

$o = @'
function topic()
    local s=state()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function pkm_owner() -- COOP: items13 pkm_owner: the living player who carries the PKM (the host first)
    local o=coop_talk and coop_talk.carrier and coop_talk.carrier(item)
    if o then return o end
    if db.actor:object(item) then return db.actor end
end

function topic() -- COOP: items13 pkm_topic
    local s=state()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: PKM of Zulus: any player may carry it (topic) (edit 70)' '-- COOP: items13 pkm_topic' $o $n

$o = @'
        if s.phase=="deliver" and db.actor:object(item) then return "pf_skad_tower_delivery" end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if s.phase=="deliver" and pkm_owner() then return "pf_skad_tower_delivery" end -- COOP: items13 pkm_line
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: PKM of Zulus: the delivery line (edit 70)' '-- COOP: items13 pkm_line' $o $n

$o = @'
    local found=a:object(item)
    if found then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local owner=pkm_owner() -- COOP: items13 pkm_any
    local found=owner and owner:object(item)
    if found then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: PKM of Zulus: the stage sees the pickup of any player (edit 70)' '-- COOP: items13 pkm_any' $o $n

$o = @'
    local pkm=db.actor:object(item)
    local o=dialogs.who_is_npc(first,second)
    if not pkm or not o or o:section()~=home then return end
    s.phase="ammo"
    db.actor:transfer_item(pkm,o)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local owner=pkm_owner() -- COOP: items13 pkm_give
    local pkm=owner and owner:object(item)
    local o=dialogs.who_is_npc(first,second)
    if not pkm or not o or o:section()~=home then return end
    s.phase="ammo"
    owner:transfer_item(pkm,o)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: PKM of Zulus: hand over from the owner (edit 70)' '-- COOP: items13 pkm_give' $o $n

$o = @'
    if s and s.phase=="ammo" then s.phase,s.ammo,s.paid="pay",sec,0 end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if s and s.phase=="ammo" then
        s.phase,s.ammo,s.paid="pay",sec,0
        s.payto=coop_talk and coop_talk.story_actor and coop_talk.story_actor() or nil -- COOP: talk24 tower_payto
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: Zulus ammo: remember who chose it (edit 70)' '-- COOP: talk24 tower_payto' $o $n

$o = @'
    local a=db.actor
    local sim=alife(); if not sim then return end -- COOP: skad2 tower_reward
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local a=coop_talk and coop_talk.payee and coop_talk.payee(s.payto) or db.actor -- COOP: talk24 tower_to
    local sim=alife(); if not sim then return end -- COOP: skad2 tower_reward
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: Zulus ammo: to the one who chose it (edit 70)' '-- COOP: talk24 tower_to' $o $n

$o = @'
    news_manager.relocate_item(a,"in",s.ammo,300)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if a:id()~=db.actor:id() then coop_talk.news_item(a:id(),s.ammo,300) -- COOP: talk24 tower_news
    else news_manager.relocate_item(a,"in",s.ammo,300) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadTower 'pf_skad_tower.script: Zulus ammo: the message to the one who got it (edit 70)' '-- COOP: talk24 tower_news' $o $n

$o = @'
    s.phase,s.ammo,s.total,s.paid="chosen",ammo,count,0
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    s.phase,s.ammo,s.total,s.paid="chosen",ammo,count,0
    s.payto=coop_talk and coop_talk.story_actor and coop_talk.story_actor() or nil -- COOP: talk24 walk_payto
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: Walk ammo: remember who chose it (edit 71)' '-- COOP: talk24 walk_payto' $o $n

$o = @'
    local a=db.actor
    local sim=alife(); if not sim then return end -- COOP: skad2 walk_pay
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local a=coop_talk and coop_talk.payee and coop_talk.payee(s.payto) or db.actor -- COOP: talk24 walk_to
    local sim=alife(); if not sim then return end -- COOP: skad2 walk_pay
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: Walk ammo: to the one who chose it (edit 71)' '-- COOP: talk24 walk_to' $o $n

$o = @'
    news_manager.relocate_item(a,"in",s.ammo,s.total)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if a:id()~=db.actor:id() then coop_talk.news_item(a:id(),s.ammo,s.total) -- COOP: talk24 walk_news
    else news_manager.relocate_item(a,"in",s.ammo,s.total) end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadWalk 'pf_skad_walk.script: Walk ammo: the message to the one who got it (edit 71)' '-- COOP: talk24 walk_news' $o $n

$o = @'
    local valid=s.phase=="player" and h.who==db.actor:id()
    h.who,h.bone_index,h.deadly_hit=nil,nil,false
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local pls=coop_actor and coop_actor.players and coop_actor.players() -- COOP: talk25 brother_hit (the shot of any player counts)
    local valid=s.phase=="player" and (h.who==db.actor:id() or (pls~=nil and pls[h.who]~=nil))
    h.who,h.bone_index,h.deadly_hit=nil,nil,false
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadPast 'pf_skad_past.script: the brother of Kurenkov counts the shot of any player (edit 72)' '-- COOP: talk25 brother_hit' $o $n

# ---- Edits 73-79 (skad9): the findings of the co-op test of the Skadovsk story (2026-12-29) ----
# 73: a journey in the window: an emission that stopped the journey really starts (as in solo)
$o = @'
		if (result.minutes or 0) > 0 then
			if surge_manager and surge_manager.get_surge_manager then
				surge_manager.get_surge_manager().time_forwarded = true
			end
			if psi_storm_manager and psi_storm_manager.get_psi_storm_manager then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if (result.minutes or 0) > 0 then
			-- COOP: skad9 surge_jump -- as in solo, a journey does not tell the surge manager that time was skipped (that postponed a due surge by 3 hours after the travel had already stopped for it)
			if psi_storm_manager and psi_storm_manager.get_psi_storm_manager then
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $filesBeacons 'lz_nm_beacons.script: journey window: the emission is not postponed (edit 73)' 'COOP: skad9 surge_jump' $o $n

# 74: no emission during the operation at PMK-169
$o = @'
		if(xr_logic.pick_section_from_condlist(get_story_object("actor"), nil, self.condlist) ~= "true") then
			return
		end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
		if(xr_logic.pick_section_from_condlist(get_story_object("actor"), nil, self.condlist) ~= "true") then
			return
		end
		-- COOP: skad9 surge_pmk -- no emission while the Skadovsk operation at PMK-169 runs
		if coop_skad and coop_skad.surge_blocked and coop_skad.surge_blocked() then
			return
		end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $files47 'surge_manager.script: no emission during the PMK-169 operation (edit 74)' 'COOP: skad9 surge_pmk' ($o + "`n") ($n + "`n")

$skad9Dir = Join-Path $GameDir 'ixr_addons\~pf-skad\scripts'
$skad9Wh = @((Join-Path $skad9Dir 'pf_skad_warehouse.script'))
# 75: after the warehouse cutscene the partner stands 1 m behind the leader (his head was inside the camera)
$o = @'
coop_net.skad_tp_all(vector():set(origin), axis) end -- COOP: skad3 wh_tp
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local d = vector():set(axis.x - origin.x, 0, axis.z - origin.z); d:normalize(); coop_net.skad_tp_all(vector():set(origin.x - d.x, origin.y, origin.z - d.z), axis) end -- COOP: skad3 wh_tp (skad9 wh_back: the partner 1 m behind the leader)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skad9Wh 'pf_skad_warehouse.script: partner 1 m back after the cutscene (edit 75)' 'skad9 wh_back' $o $n

# 76: the order lines of Skull and of the guard at the post go to the partners
$n = @'

-- COOP: skad9 wh_lines -- the order lines (Skull, the guard at the post, the reports) are drawn by update_speech on the host only; the partners get the same subtitle
local coop_sent
local coop_update_speech = update_speech
function update_speech(scene, now)
    coop_update_speech(scene, now)
    if alife() == nil or not (coop_net and coop_net.skad_wh) then return end
    local line = scene and scene.order_line
    local key = (line and shown == line.key) and line.key or nil
    if key ~= coop_sent then
        coop_sent = key
        if key then coop_net.skad_wh("sub", game.translate_string(line.speaker or "pf_skad_skull_name") .. ";" .. key)
        else coop_net.skad_wh("subhide", "") end
    end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-Append $skad9Wh[0] 'pf_skad_warehouse.script: order lines for every player (edit 76)' 'COOP: skad9 wh_lines' ($n + "`n")

# 77: the triangulation: a partner can search, place a pelengator and everyone hears the thoughts
$n = @'

-- COOP: skad9 finders -- a partner can place a pelengator and search the building; the thoughts are heard by everyone with the nick of the one who speaks (coop_skad.script)
function coop_sites() return sites end

local coop_tell = tell
tell = function(name, key, icon)
    if type(key) ~= "number" or not (coop_skad and coop_skad.news) then return coop_tell(name, key, icon) end
    local s = pf_skad_orders.state()
    xr_sound.set_sound_play(db.actor:id(), "pda_tips")
    coop_skad.news((s and s.coop_by) or coop_skad.my_nick(), "pf_skad_tri_" .. key, icon, 6200)
end

local coop_place_orig = place
place = function(s, now)
    local before = s.count
    coop_place_orig(s, now)
    if s.count ~= before and coop_skad then s.coop_by = coop_skad.my_nick() end
end

local coop_install = install
function install(item)
    if alife() == nil then -- a partner: the host places it
        if coop_skad and coop_skad.client_install then coop_skad.client_install(item) end
        return false
    end
    return coop_install(item)
end

-- host: the request of a partner (the same checks as near() + place(), for his position and his item)
function coop_place(actor_id, item_id)
    local s = pf_skad_orders.state()
    if not s or s.tri ~= "place" or level.name() ~= "pripyat_full" or s.thought then return end
    local pl = level.object_by_id(actor_id)
    local it = level.object_by_id(item_id)
    if not pl or not pl:alive() or not it or it:section() ~= device_section then return end
    local server = alife():object(item_id, true)
    if not server or server.parent_id ~= actor_id then return end
    local a = pl:position()
    local i, best = nil, 100
    for n, p in ipairs(sites) do
        if not s.placed[n] then
            local d = (p.x - a.x) ^ 2 + (p.y - a.y) ^ 2 + (p.z - a.z) ^ 2
            if d <= best then i, best = n, d end
        end
    end
    if not i then return end
    local dir = pl:direction()
    local len = math.sqrt(dir.x * dir.x + dir.z * dir.z)
    local x, z = 1, 0
    if len > 0.001 then x, z = dir.x / len, dir.z / len end
    local pos = vector():set(a.x + x * 1.5, a.y, a.z + z * 1.5)
    local ground = ray_pick()
    ground:set_flags(3)
    ground:set_range(6)
    ground:set_ignore_object(pl)
    ground:set_position(vector():set(pos.x, a.y + 2, pos.z))
    ground:set_direction(vector():set(0, -1, 0))
    if not ground:query() then return end
    pos.y = a.y + 2 - ground:get_distance() - 0.02
    local world = alife():create("pf_skad_finder_world", pos, sites[i].vertex, sites[i].graph)
    if not world then return end
    world.angle = vector():set(0, math.atan2(dir.x, dir.z), 0)
    s.placed[i] = world.id
    s.count = s.count + 1
    s.thought = 1100
    s.coop_by = tostring(pl:name())
    if s.count == #sites then s.tri = "wait" s.remaining = 10000 end
    alife():release(server, true)
    if rt then rt.ready = time_global() + 3500 end
    remove_hint()
end

local coop_check = check_search
check_search = function(scene, a)
    if not (coop_skad and coop_skad.searchers) then return coop_check(scene, a) end
    if not scene or not scene.deployed or scene.phase ~= "search" then return end
    local i = scene.search_step or 1
    if scene.sentry_active or scene.codes_taken or scene.guide_key ~= i then return end
    local p = search_sites[i]
    for _, pl in ipairs(coop_skad.searchers()) do -- the host first
        if not pl.o:is_talking() then
            local pos = pl.o:position()
            if (pos.x - p.x) ^ 2 + (pos.y - p.y) ^ 2 + (pos.z - p.z) ^ 2 <= 25 then
                if i == #search_sites then scene.sentry_active = true return end
                scene.search_step = i + 1
                xr_sound.set_sound_play(a:id(), "pda_tips")
                coop_skad.news(pl.nick, "pf_skad_kit_thought_" .. i, "pf_actor_thought_icon", 5200)
                return
            end
        end
    end
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-Append (Join-Path $skad9Dir 'pf_skad_finders.script') 'pf_skad_finders.script: pelengators and search thoughts for every player (edit 77)' 'COOP: skad9 finders' ($n + "`n")

# 78: Kotov gives the mission gear only when the partners next to the leader are undressed too
$n = @'

-- COOP: skad9 kit_clear -- everyone who stands with the leader must be undressed before the gear is issued to all of them (coop_skad.script)
local coop_topic = topic
function topic()
    local r = coop_topic()
    if r == "pf_skad_kit_ready" and coop_skad and coop_skad.others_dressed and coop_skad.others_dressed() then return "pf_skad_kit_full" end
    return r
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-Append (Join-Path $skad9Dir 'pf_skad_kit.script') 'pf_skad_kit.script: the partners are undressed too (edit 78)' 'COOP: skad9 kit_clear' ($n + "`n")

# 79: Boroda and Noah: a partner has the prices and lists of the counter and the window opens on his machine
$n = @'

-- COOP: skad9 trade_client -- the copy of the counter NPC on a partner gets the same trade tables; the dialog line that opens the window runs on the host and is passed on
function coop_client_policy(npc)
    local section = npc and npc:section()
    if not section or not counters[section] then return false end
    build_policy()
    npc:buy_condition(policy, section .. "_buy")
    npc:sell_condition(policy, section .. "_sell")
    return true
end

local coop_open_trade = open_trade
function open_trade(first, second)
    local npc = first
    if not npc or not counters[npc:section()] then npc = second end
    if npc and counters[npc:section()] and coop_talk and coop_talk.coop_open_remote and coop_talk.coop_open_remote(npc) then return end
    return coop_open_trade(first, second)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-Append (Join-Path $skad9Dir 'pf_skad_trade.script') 'pf_skad_trade.script: trade of a partner with Boroda and Noah (edit 79)' 'COOP: skad9 trade_client' ($n + "`n")

# ---- Edits 80-85 (skad9 audit): story places that looked at the host only ----
# 80: the guard at the door of the warehouse: the Colt of ANY player takes him down (the partners get a Colt too)
$o = @'
    if not who or who:id()~=db.actor:id() or not o:alive() then return end
    local gun=db.actor:active_item()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local pls=coop_actor and coop_actor.players and coop_actor.players() -- COOP: skad9 sentry_any
    if not who or (who:id()~=db.actor:id() and not (pls and pls[who:id()])) or not o:alive() then return end
    local gun=who:active_item()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $skad9Dir 'pf_skad_base.script')) 'pf_skad_base.script: the door guard: a hit of any player counts (edit 80)' 'COOP: skad9 sentry_any' $o $n

# 81, 82: the march: any player near the NPC starts it and lets it go on
$o = @'
    elseif db.actor:position():distance_to_sqr(p.pos)<=12^2 then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    elseif db.actor:position():distance_to_sqr(p.pos)<=12^2 or (coop_skad and coop_skad.near and coop_skad.near(p.pos,12^2)) then -- COOP: skad9 march_wait
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $skad9Dir 'pf_skad_march.script')) 'pf_skad_march.script: the pause ends for any player (edit 81)' 'COOP: skad9 march_wait' $o $n

$o = @'
        if o:position():distance_to_sqr(db.actor:position())>18^2 then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if o:position():distance_to_sqr(db.actor:position())>18^2 and not (coop_skad and coop_skad.near and coop_skad.near(o:position(),18^2)) then return end -- COOP: skad9 march_start
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $skad9Dir 'pf_skad_march.script')) 'pf_skad_march.script: any player starts it (edit 82)' 'COOP: skad9 march_start' $o $n

# 83, 84: the rescue: the room and the wounded are found by any player
$o = @'
    if db.actor:position():distance_to_sqr(floor.pos)>25^2 then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if db.actor:position():distance_to_sqr(floor.pos)>25^2 and not (coop_skad and coop_skad.near and coop_skad.near(floor.pos,25^2)) then return end -- COOP: skad9 rescue_room
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $skad9Dir 'pf_skad_rescue.script')) 'pf_skad_rescue.script: the room is prepared for any player (edit 83)' 'COOP: skad9 rescue_room' $o $n

$o = @'
            or a:distance_to_sqr(posts.floor.pos)<3^2) then
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
            or a:distance_to_sqr(posts.floor.pos)<3^2 or (coop_skad and coop_skad.near and (coop_skad.near(p,3^2) or coop_skad.near(posts.floor.pos,3^2)))) then -- COOP: skad9 rescue_find
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $skad9Dir 'pf_skad_rescue.script')) 'pf_skad_rescue.script: any player finds (edit 84)' 'COOP: skad9 rescue_find' $o $n

# 85: the assault goes on while ANY player is at the base
$o = @'
    local active=db.actor:position():distance_to_sqr(line[3].pos)<170^2
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local active=db.actor:position():distance_to_sqr(line[3].pos)<170^2 or (coop_skad and coop_skad.near and coop_skad.near(line[3].pos,170^2)) -- COOP: skad9 front_active
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $skad9Dir 'pf_skad_front.script')) 'pf_skad_front.script: the assault is active for any player (edit 85)' 'COOP: skad9 front_active' $o $n

# 86: the door of the guard room (edit 60 put coop_toggle_door above the local function it calls: nil global on the host)
$o = @'
function coop_toggle_door(o)
    local s=current()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local prepare -- COOP: skad10 room_fwd
function coop_toggle_door(o)
    local s=current()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRoom 'pf_skad_room.script: a client can use the guard room door (edit 86)' 'COOP: skad10 room_fwd' $o $n
$o = @'
local function prepare(b,s)
    if b.physics then return true end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function prepare(b,s) -- COOP: skad10 room_def
    if b.physics then return true end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRoom 'pf_skad_room.script: the door setup is visible to the client request (edit 86)' 'COOP: skad10 room_def' $o $n
$o = @'
                local ph=self.object:get_physics_object()
                if ph then ph:stop_anim(); ph:anim_time_set(st.open and opened or 0) end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
                local ph=self.object:get_physics_object()
                if ph then -- COOP: skad10 room_anim (the door slides as on the host)
                    local target,now=st.open and opened or 0,time_global()
                    st.t=st.t or target
                    local dt=math.max(0,math.min(66,now-(st.last or now)))*0.002
                    st.last=now
                    st.t=target>st.t and math.min(target,st.t+dt) or math.max(target,st.t-dt)
                    ph:stop_anim(); ph:anim_time_set(st.t)
                end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti $skadRoom 'pf_skad_room.script: the client sees the door slide (edit 86)' 'COOP: skad10 room_anim' $o $n

# 87: the achievement "Shield of Duty" for every player
$o = @'
        tr("pf_skad_duty_shield_descr"),"pf_skad_duty_shield_news",0,10000)
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        tr("pf_skad_duty_shield_descr"),"pf_skad_duty_shield_news",0,10000)
    if coop_skad and coop_skad.shield_awarded then coop_skad.shield_awarded() end -- COOP: skad10 shield_all
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $skad9Dir 'pf_skad_orders.script')) 'pf_skad_orders.script: the achievement is shown to every player (edit 87)' 'COOP: skad10 shield_all' $o $n

# 88: a save with many corpses: they spawn before the player, the corpse cleaner asked db.actor for its position
$o = @'
	local actor = db.actor
	local actor_pos = actor:position()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local actor = db.actor
	if actor == nil then return nil end -- COOP: corpse1 (in co-op the saved corpses spawn before the player)
	local actor_pos = actor:position()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMulti @((Join-Path $GameDir 'gamedata\scripts\release_body_manager.script')) 'release_body_manager.script: loading a save with many corpses (edit 88)' 'COOP: corpse1' $o $n

# 89: a loaded save in co-op gives the items new numbers: the story of Skadovsk did not find what it had issued and left it to the host
$n = @'

-- COOP: skad11 receipts -- a loaded save in co-op makes every item of a player anew under a new number, while the story keeps
-- the numbers of what it has issued: it did not find the exosuit, the machine gun and the medkits and took them for returned.
-- A lost number is replaced with the item of the same quest section. Nothing is exchanged until the loaded items are back.
local coop_who, coop_since, coop_next, coop_junk = nil, 0, 0, {}
local function coop_settled()
    local a = db.actor
    if not a then return false end
    if a:id() ~= coop_who then coop_who, coop_since = a:id(), time_global() end
    return time_global() - coop_since >= 15000
end

local function coop_rebind()
    local k, a = kit(), db.actor
    if not k or not a then return end
    local function fix(t, key, section)
        local id = t and t[key]
        if not id or owned(id, section) then return end
        local it = a:object(section)
        if it and owned(it:id(), section) then t[key] = it:id() end
    end
    local f = k.scene and k.scene.front
    fix(k.ids, 1, gear[1])
    fix(k.ids, 3, gear[3])
    fix(f, "radio", "pf_skad_duty_radio")
    fix(f and f.gear, "suit", suit)
    fix(f and f.gear, "pkm", pkm)
end

local coop_recover_meds = recover_meds
recover_meds = function(a, g)
    if g.med_ids then
        local ids, used = {}, {}
        for _, id in ipairs(g.med_ids) do
            if not used[id] and owned(id, "medkit_army") then ids[#ids + 1] = id used[id] = true end
        end
        local lost = #g.med_ids - #ids
        if lost > 0 then
            a:iterate_inventory(function(_, it)
                local id = it:id()
                if lost > 0 and not used[id] and it:section() == "medkit_army" and owned(id, "medkit_army") then
                    ids[#ids + 1] = id used[id] = true lost = lost - 1
                end
            end, a)
        end
        g.med_ids = ids
    end
    return coop_recover_meds(a, g)
end

local coop_hand_back = hand_back
hand_back = function(f)
    if not f.cleared and not coop_settled() then return false end
    coop_rebind()
    return coop_hand_back(f)
end

local coop_arm = arm
function arm(k)
    if not coop_settled() then return false end
    coop_rebind()
    return coop_arm(k)
end

local coop_camp_reward = camp_reward
function camp_reward()
    if not coop_settled() then return end
    coop_rebind()
    return coop_camp_reward()
end

local coop_update = update
function update(k, now, runtime)
    if coop_settled() and now >= coop_next then
        coop_next = now + 1000
        coop_rebind()
        -- a save made after the story took the lost items for returned: they are still here and cannot be dropped
        local f = k.scene and k.scene.front
        if f and f.cleared then
            for _, sec in ipairs({ suit, pkm, "ammo_skad_zulus_pkm" }) do
                local it = db.actor:object(sec)
                if it then return_item(it:id(), sec, coop_junk, sec) end
            end
        end
    end
    return coop_update(k, now, runtime)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-Append (Join-Path $skad9Dir 'pf_skad_kit.script') 'pf_skad_kit.script: the gear is taken back after a loaded save too (edit 89)' 'COOP: skad11 receipts' ($n + "`n")

# 90: a loaded save in co-op: the people of Skadovsk spawn before the player and ask for poses which the script declares only from his update
$n = @'

-- COOP: skad11 poses -- the poses are declared from the update of the player; in co-op the people of Skadovsk spawn before him
-- (coop_saves.script asks for them with the first unknown pose).
function coop_register()
    if not runtime then reset() end
    return register_poses()
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-Append (Join-Path $skad9Dir 'pf_skadovsk.script') 'pf_skadovsk.script: the poses are declared early after a loaded save (edit 90)' 'COOP: skad11 poses' ($n + "`n")

# 91: dev.160 client-side alife() guards for optional addons (~pf-shade, ~rkt-fit, ~HideoutFurniture table game)
$shadeFile = @((Join-Path $GameDir 'ixr_addons\~pf-shade\scripts\pf_shade.script'))
$o = @'
function I.tick()
    local a,dev=db.actor,device()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function I.tick()
    if not alife() then return end -- COOP: dev160 pf_shade_alife
    local a,dev=db.actor,device()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $shadeFile 'pf_shade.script: I.tick() alife guard (edit 91)' 'COOP: dev160 pf_shade_alife' $o $n

$rktVisitsFile = @((Join-Path $GameDir 'ixr_addons\~rkt-fit\scripts\pf_rkt_visits.script'))
$o = @'
function can_invite(a,b)
    local n,r,k,ctx,v=talk(a,b)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function can_invite(a,b)
    if not alife() then return false end -- COOP: dev160 pf_rkt_visits_can_invite
    local n,r,k,ctx,v=talk(a,b)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktVisitsFile 'pf_rkt_visits.script: can_invite() alife guard (edit 91)' 'COOP: dev160 pf_rkt_visits_can_invite' $o $n

$o = @'
function invite(a,b)
    rt.reply="full"
    if not can_invite(a,b) then return end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function invite(a,b)
    rt.reply="full"
    if not alife() then return end -- COOP: dev160 pf_rkt_visits_invite
    if not can_invite(a,b) then return end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktVisitsFile 'pf_rkt_visits.script: invite() alife guard (edit 91)' 'COOP: dev160 pf_rkt_visits_invite' $o $n

$tableGameFile = @((Join-Path $GameDir 'ixr_addons\~HideoutFurniture\scripts\pf_table_game.script'))
$o = @'
local function request(actor,npc,mode,rival)
    if state.match or not actor or not npc or level.name()~="pripyat_full" then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function request(actor,npc,mode,rival)
    if not alife() then return false end -- COOP: dev160 pf_table_game_request
    if state.match or not actor or not npc or level.name()~="pripyat_full" then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $tableGameFile 'pf_table_game.script: request() alife guard (edit 91)' 'COOP: dev160 pf_table_game_request' $o $n

# 92: Yanov radio spawns in coop (CActorMP is not in A-Life registry) and plays on pure clients
$yanovRadioFile = @((Join-Path $GameDir 'ixr_addons\zz_radio_yanov\scripts\pf_yanov_radio_spawn.script'))
$o = @'
	local sim = alife()
	if not sim or not sim:object(db.actor:id(), true) then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
	local sim = alife()
	if not sim or not sim:actor() then return false end -- COOP: yanov_radio_alife_actor (CActorMP is not in A-Life registry)
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $yanovRadioFile 'pf_yanov_radio_spawn.script: spawn in coop via sim:actor() (edit 92)' 'COOP: yanov_radio_alife_actor' $o $n

$o = @'
function is_primary(id)
	-- Extra copies stay silent and noninteractive until deferred removal.
	return runtime.canonical_id == id
end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function is_primary(id)
	-- Extra copies stay silent and noninteractive until deferred removal.
	if not alife() then return true end -- COOP: yanov_radio_client_primary (host enforces single canonical radio)
	return runtime.canonical_id == id
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $yanovRadioFile 'pf_yanov_radio_spawn.script: allow playback on clients (edit 92)' 'COOP: yanov_radio_client_primary' $o $n

# 93: ~rkt-fit P0 + P1 core (board dialog remote guard, ceasefire for all players, distant check for all players)
$rktBoardDialogFile = @((Join-Path $GameDir 'ixr_addons\~rkt-fit\scripts\pf_rkt_board_dialog.script'))
$o = @'
local function opponent(a,b,topic)
    local actor=db.actor
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function opponent(a,b,topic)
    if coop_talk and coop_talk.is_remote_actor and coop_talk.is_remote_actor() then return end -- COOP: dev160 rkt_board_remote
    local actor=db.actor
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktBoardDialogFile 'pf_rkt_board_dialog.script: skip board game offer for remote actor (edit 93)' 'COOP: dev160 rkt_board_remote' $o $n

$rktFitFile = @((Join-Path $GameDir 'ixr_addons\~rkt-fit\scripts\pf_rkt_fit.script'))
$o = @'
        if inside(n) and inside(enemy) and IsStalker(n) and (enemy==db.actor or IsStalker(enemy)) then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        if inside(n) and inside(enemy) and IsStalker(n) and (enemy==db.actor or IsStalker(enemy) or (coop_actor and coop_actor.players and coop_actor.players()[enemy:id()]~=nil)) then return false end -- COOP: dev160 rkt_ceasefire_players
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktFitFile 'pf_rkt_fit.script: ceasefire covers all coop players (edit 93)' 'COOP: dev160 rkt_ceasefire_players' $o $n

$o = @'
    local distant=(pos.x-934.5)^2+(pos.z+162)^2>48*48
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local distant=(pos.x-934.5)^2+(pos.z+162)^2>48*48 and not (coop_actor and coop_actor.any_player_near_xz and coop_actor.any_player_near_xz(934.5,-162,48*48)) -- COOP: dev160 rkt_distant_players
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktFitFile 'pf_rkt_fit.script: distant check includes all coop players (edit 93)' 'COOP: dev160 rkt_distant_players' $o $n

# 94: ~rkt-fit orders delivery notifications for remote actor
$rktOrdersFile = @((Join-Path $GameDir 'ixr_addons\~rkt-fit\scripts\pf_rkt_orders.script'))
$o = @'
    db.actor:give_money(reward)
    pcall(game_stats.money_quest_update,reward)
    pcall(news_manager.relocate_item,db.actor,"out",sec,amount)
    pcall(news_manager.relocate_money,db.actor,"in",reward)
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    db.actor:give_money(reward)
    if coop_talk and coop_talk.is_remote_actor and coop_talk.is_remote_actor() then -- COOP: dev160 rkt_orders_remote
        pcall(coop_talk.news_item,db.actor:id(),sec,amount,"out")
        pcall(coop_talk.news_money,db.actor:id(),reward)
    else
        pcall(game_stats.money_quest_update,reward)
        pcall(news_manager.relocate_item,db.actor,"out",sec,amount)
        pcall(news_manager.relocate_money,db.actor,"in",reward)
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktOrdersFile 'pf_rkt_orders.script: route delivery news to remote actor (edit 94)' 'COOP: dev160 rkt_orders_remote' $o $n

# 95: ~rkt-fit supply trade for remote actor + client policy/filter exports
$rktSupplyFile = @((Join-Path $GameDir 'ixr_addons\~rkt-fit\scripts\pf_rkt_supply.script'))
$o = @'
    display=tech and {id=n:id(),tech=true,key=key} or nil
    set_filters(n,tech,tech and key or nil)
    actor:switch_to_trade()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if coop_talk and coop_talk.is_remote_actor and coop_talk.is_remote_actor() then -- COOP: dev160 rkt_supply_offer
        display={id=n:id(),tech=tech,key=key,coop_aid=actor:id()}
        set_filters(n,tech,tech and key or nil)
        coop_talk.coop_open_rkt_trade(n,tech,tech and key or nil)
        return
    end
    display=tech and {id=n:id(),tech=true,key=key} or nil
    set_filters(n,tech,tech and key or nil)
    actor:switch_to_trade()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktSupplyFile 'pf_rkt_supply.script: open trade on remote client in offer (edit 95)' 'COOP: dev160 rkt_supply_offer' $o $n

$o = @'
    display={id=n:id(),key=key,pending=pending,deadline=time_global()+3500}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    display={id=n:id(),key=key,pending=pending,deadline=time_global()+3500,coop_aid=coop_talk and coop_talk.is_remote_actor and coop_talk.is_remote_actor() and actor:id() or nil} -- COOP: dev160 rkt_supply_shelf
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktSupplyFile 'pf_rkt_supply.script: track remote actor in select_shelf (edit 95)' 'COOP: dev160 rkt_supply_shelf' $o $n

$o = @'
    if display.pending then
        local actor=db.actor
        if not actor:is_talking() or not n:is_talking() or not has_furniture() or
            not actor:is_trade_enabled() or not n:is_trade_enabled() or trading(display.id) then display=nil; return end
        if time_global()<display.deadline then
            while #display.pending>0 do
                local item=level.object_by_id(display.pending[#display.pending])
                if not item or not item:parent() or item:parent():id()~=n:id() then return end
                display.pending[#display.pending]=nil
            end
        end
        display.pending=nil
        set_filters(n,false,display.key)
        actor:switch_to_trade()
    elseif not trading(display.id) then
        set_filters(n,display.tech)
        display=nil
    end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if display.pending then
        local actor=display.coop_aid and level.object_by_id(display.coop_aid) or db.actor -- COOP: dev160 rkt_supply_update
        if not actor or not actor:is_talking() or not n:is_talking() or not has_furniture() or
            not actor:is_trade_enabled() or not n:is_trade_enabled() or (not display.coop_aid and trading(display.id)) then display=nil; return end
        if time_global()<display.deadline then
            while #display.pending>0 do
                local item=level.object_by_id(display.pending[#display.pending])
                if not item or not item:parent() or item:parent():id()~=n:id() then return end
                display.pending[#display.pending]=nil
            end
        end
        display.pending=nil
        set_filters(n,false,display.key)
        if display.coop_aid and coop_talk and coop_talk.coop_open_rkt_trade then
            local prev=db.actor
            db.actor=actor
            pcall(coop_talk.coop_open_rkt_trade,n,false,display.key)
            db.actor=prev
        else
            actor:switch_to_trade()
        end
    elseif not (display.coop_aid and coop_talk and coop_talk.rt_has and coop_talk.rt_has(display.coop_aid,display.id) or trading(display.id)) then
        set_filters(n,display.tech)
        display=nil
    end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktSupplyFile 'pf_rkt_supply.script: remote actor handling in update_trade (edit 95)' 'COOP: dev160 rkt_supply_update' $o $n

$o = @'
function open_decor(a,b) select_shelf(a,b,"general") end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
function open_decor(a,b) select_shelf(a,b,"general") end

-- COOP: dev160 rkt_supply_client
function coop_client_policy(n)
    if not n then return false end
    local sec=n:section()
    if sec~="pf_rkt_mech" and sec~="pf_rkt_vendor" then return false end
    prepare()
    n:buy_condition(policy,"closed")
    n:sell_condition(policy,sec=="pf_rkt_mech" and "closed" or "food")
    return true
end

function coop_client_filter(n,tech,key)
    if not n then return end
    prepare()
    if not tech and key then catalogue() end
    set_filters(n,tech,key)
end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $rktSupplyFile 'pf_rkt_supply.script: export coop_client_policy and coop_client_filter (edit 95)' 'COOP: dev160 rkt_supply_client' $o $n

# 96: ~rkt-fit bar radio sync (same pattern as skadradio)
$rktRoomFile = @((Join-Path $GameDir 'ixr_addons\~rkt-fit\scripts\pf_rkt_room.script'))
$o = @'
function bind_radio(o) o:bind_object(pf_rkt_receiver_binder(o)) end
class "pf_rkt_receiver_binder" (object_binder)
function pf_rkt_receiver_binder:__init(o) super(o)
    self.on = true
    self.due = 0
end
function pf_rkt_receiver_binder:net_spawn(server)
    if not object_binder.net_spawn(self,server) then return false end
    self.object:set_nonscript_usable(false)
    self.object:set_callback(callback.use_object,self.toggle,self)
    self:tip()
    return true
end
function pf_rkt_receiver_binder:tip()
    self.object:set_tip_text(self.on and "pf_rkt_off" or "pf_rkt_on")
end
function pf_rkt_receiver_binder:stop()
    if self.audio then
        self.audio:stop()
        self.audio = nil
        self.track = nil
    end
end
function pf_rkt_receiver_binder:toggle(o,who)
    if not who or not db.actor or who:id() ~= db.actor:id() then return end
    self.on = not self.on
    self.due = 0
    if not self.on then self:stop() end
    self:tip()
end
function pf_rkt_receiver_binder:update(delta)
    object_binder.update(self,delta)
    if not self.on or not db.actor or device().precache_frame>0 then return end
    local now=time_global()
    if now < self.due then return end
    self.due=now+650
    local p=self.object:position()
    local d=p:distance_to_sqr(db.actor:position())
    if d>55*55 then self:stop(); return end
    local stages=alife_storage_manager.get_state().pf_rkt_stages
    local track=stages and tracks[stages.bartender] or (not stages and tracks.barman)
    if self.track~=track then self:stop() end
    if not track then return end
    if not self.audio then
        if d>50*50 then return end
        self.track=track
        self.audio=sound_object(track)
    end
    if not self.audio:playing() then
        self.audio:play_at_pos(self.object,p,0,sound_object.s3d+sound_object.looped)
        -- A bulkhead attenuates to 40%. The two quieter recordings otherwise
        -- fall below the 0.01 mix threshold at 15% effects. TCh has 2x base gain.
        self.audio.volume=track==tracks.barman and 0.15 or 0.20
    end
end
function pf_rkt_receiver_binder:net_destroy()
    self:stop()
    self.object:set_callback(callback.use_object,nil)
    object_binder.net_destroy(self)
end
'@
$o = $o.Replace("`r`n", "`n").Replace("`n", "`r`n")
$n = @'
local rkt_binders={} -- COOP: dev160 rkt_radio_sync
function bind_radio(o) o:bind_object(pf_rkt_receiver_binder(o)) end
class "pf_rkt_receiver_binder" (object_binder)
function pf_rkt_receiver_binder:__init(o) super(o)
    self.on = true
    self.due = 0
end
function pf_rkt_receiver_binder:net_spawn(server)
    if not object_binder.net_spawn(self,server) then return false end
    rkt_binders[self.object:id()]=self
    self.object:set_nonscript_usable(false)
    self.object:set_callback(callback.use_object,self.toggle,self)
    self:tip()
    if not alife() and coop_net and coop_net.send_host then
        coop_net.send_host("rktradio_req",tostring(self.object:id()))
    end
    return true
end
function pf_rkt_receiver_binder:tip()
    self.object:set_tip_text(self.on and "pf_rkt_off" or "pf_rkt_on")
end
function pf_rkt_receiver_binder:stop()
    if self.audio then
        self.audio:stop()
        self.audio = nil
        self.track = nil
    end
end
function pf_rkt_receiver_binder:toggle(o,who)
    if not who or not db.actor or who:id() ~= db.actor:id() then return end
    if not alife() then
        if coop_net and coop_net.send_host then coop_net.send_host("rktradio_use",tostring(self.object:id())) end
        return
    end
    self.on = not self.on
    self.due = 0
    if not self.on then self:stop() end
    self:tip()
    coop_broadcast(self.object:id())
end
function pf_rkt_receiver_binder:update(delta)
    object_binder.update(self,delta)
    if not self.on or not db.actor or device().precache_frame>0 then return end
    local now=time_global()
    if now < self.due then return end
    self.due=now+650
    local p=self.object:position()
    local d=p:distance_to_sqr(db.actor:position())
    if d>55*55 then self:stop(); return end
    local track
    if alife() then
        local stages=alife_storage_manager.get_state().pf_rkt_stages
        local bt=stages and (stages.bartender or "") or "barman"
        if self.coop_bt~=bt then
            self.coop_bt=bt
            if coop_net and coop_net.rkt_radio then coop_net.rkt_radio(self.object:id(),self.on,bt) end
        end
        track=stages and tracks[stages.bartender] or (not stages and tracks.barman)
    else
        track=self.coop_track
    end
    if self.track~=track then self:stop() end
    if not track then return end
    if not self.audio then
        if d>50*50 then return end
        self.track=track
        self.audio=sound_object(track)
    end
    if not self.audio:playing() then
        self.audio:play_at_pos(self.object,p,0,sound_object.s3d+sound_object.looped)
        -- A bulkhead attenuates to 40%. The two quieter recordings otherwise
        -- fall below the 0.01 mix threshold at 15% effects. TCh has 2x base gain.
        self.audio.volume=track==tracks.barman and 0.15 or 0.20
    end
end
function pf_rkt_receiver_binder:net_destroy()
    rkt_binders[self.object:id()]=nil
    self:stop()
    self.object:set_callback(callback.use_object,nil)
    object_binder.net_destroy(self)
end
function coop_apply(id,on,bartender)
    local b=rkt_binders[id]
    if not b then return end
    b.on=on==true
    b.coop_track=bartender and tracks[bartender] or nil
    b.due=0
    if not b.on then b:stop() end
    b:tip()
end
function coop_broadcast(id)
    local b=rkt_binders[id]
    if not b or not alife() then return end
    local stages=alife_storage_manager.get_state().pf_rkt_stages
    local bt=stages and (stages.bartender or "") or "barman"
    b.coop_bt=bt
    if coop_net and coop_net.rkt_radio then coop_net.rkt_radio(id,b.on,bt) end
end
function coop_toggle(id)
    local b=rkt_binders[id]
    if not b or not alife() then return end
    b.on=not b.on
    b.due=0
    if not b.on then b:stop() end
    b:tip()
    coop_broadcast(id)
end
'@
$n = $n.Replace("`r`n", "`n").Replace("`n", "`r`n")
Plan-LiteralMultiIfInstalled $rktRoomFile 'pf_rkt_room.script: sync Raketa bar radio across coop (edit 96)' 'COOP: dev160 rkt_radio_sync' $o $n

# 97: ~pf-echo hijack vehicle callbacks + waves multi-player targeting
$echoHijackFile = @((Join-Path $GameDir 'ixr_addons\~pf-echo\scripts\pf_echo_hijack.script'))
$o = @'
    RegisterScriptCallback("save_state",save_state)
end
on_game_start()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    RegisterScriptCallback("save_state",save_state)
end
function coop_bind_actor(obj) -- COOP: dev160 echo_hijack_bind
    if alife()==nil or not obj or not cfg or not cfg.available then return end
    obj:set_callback(callback.on_detach_vehicle,detach)
    obj:set_callback(callback.on_attach_vehicle,attach)
end
on_game_start()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $echoHijackFile 'pf_echo_hijack.script: export coop_bind_actor for coop players (edit 97)' 'COOP: dev160 echo_hijack_bind' $o $n

$echoWavesFile = @((Join-Path $GameDir 'ixr_addons\~pf-echo\scripts\pf_echo_waves.script'))
$o = @'
    if math.abs(p.y-origin.y)>3.5 or p:distance_to_sqr(origin)<min_actor^2
        or p:distance_to_sqr(car)<min_car^2 or protected(p) then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    if math.abs(p.y-origin.y)>3.5 or p:distance_to_sqr(origin)<min_actor^2
        or (coop_actor and coop_actor.any_player_near_xz and coop_actor.any_player_near_xz(p.x,p.z,min_actor^2)) -- COOP: dev160 echo_waves_suitable
        or p:distance_to_sqr(car)<min_car^2 or protected(p) then return false end
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $echoWavesFile 'pf_echo_waves.script: avoid spawning waves near any coop player (edit 97)' 'COOP: dev160 echo_waves_suitable' $o $n

$o = @'
local function actor_only(_,target)
    return db.actor ~= nil and target ~= nil and target:id() == db.actor:id()
end

local function pursue(o,st,now)
    if st.pf_echo_alert and now < st.pf_echo_alert then return end
    if not st.pf_echo_alert then
        o:set_enemy_callback(actor_only)
        o:skip_transfer_enemy(true)
    end
    -- Keep normal combat AI. Anchor its search near the actor, with enough
    -- room to approach from the spawn ring without triggering a retreat.
    local actor = db.actor
    local lv = actor:level_vertex_id()
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
local function actor_only(_,target)
    if target == nil then return false end -- COOP: dev160 echo_waves_players
    if db.actor ~= nil and target:id() == db.actor:id() then return true end
    local pls = coop_actor and coop_actor.players and coop_actor.players()
    return pls ~= nil and pls[target:id()] ~= nil
end

local function pursue(o,st,now)
    if st.pf_echo_alert and now < st.pf_echo_alert then return end
    if not st.pf_echo_alert then
        o:set_enemy_callback(actor_only)
        o:skip_transfer_enemy(true)
    end
    -- Keep normal combat AI. Anchor its search near the actor, with enough
    -- room to approach from the spawn ring without triggering a retreat.
    local actor = db.actor
    local best_d = actor and actor:alive() and o:position():distance_to_sqr(actor:position()) or math.huge
    local pls = coop_actor and coop_actor.players and coop_actor.players()
    if pls then
        for pid in pairs(pls) do
            local p = level.object_by_id(pid)
            if p and p:alive() then
                local d = o:position():distance_to_sqr(p:position())
                if d < best_d then best_d = d; actor = p end
            end
        end
    end
    local lv = actor:level_vertex_id()
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $echoWavesFile 'pf_echo_waves.script: target and pursue nearest living coop player (edit 97)' 'COOP: dev160 echo_waves_players' $o $n

# 98: P2 hideobj hooks (pf_shade_stage, pf_table_board, pf_table_guest)
$shadeStageFile = @((Join-Path $GameDir 'ixr_addons\~pf-shade\scripts\pf_shade_stage.script'))
$o = @'
    local se=sim:create("pf_shade",p,lv,actor:game_vertex_id())
    if not se then return false end
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
    local se=sim:create("pf_shade",p,lv,actor:game_vertex_id())
    if not se then return false end
    if coop_net and coop_net.hide_put then coop_net.hide_put(se.id) end -- COOP: dev160 hide_shade
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $shadeStageFile 'pf_shade_stage.script: hide_put for spawned shade (edit 98)' 'COOP: dev160 hide_shade' $o $n

$tableBoardFile = @((Join-Path $GameDir 'ixr_addons\~HideoutFurniture\scripts\pf_table_board.script'))
$o = @'
        local se=assert(alife():create(a.section,pos,lv,gv),"spawn failed: "..a.section)
        a.id=se.id
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        local se=assert(alife():create(a.section,pos,lv,gv),"spawn failed: "..a.section)
        a.id=se.id
        if coop_net and coop_net.hide_put then coop_net.hide_put(se.id) end -- COOP: dev160 hide_table_board
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $tableBoardFile 'pf_table_board.script: hide_put for spawned board props (edit 98)' 'COOP: dev160 hide_table_board' $o $n

$tableGuestFile = @((Join-Path $GameDir 'ixr_addons\~HideoutFurniture\scripts\pf_table_guest.script'))
$o = @'
        local se=assert(alife():create(section,pos,npc:level_vertex_id(),npc:game_vertex_id()),"spawn failed: "..section)
        local a={section=section,id=se.id}
'@
$o = $o.Replace("`r`n", "`n")
$n = @'
        local se=assert(alife():create(section,pos,npc:level_vertex_id(),npc:game_vertex_id()),"spawn failed: "..section)
        local a={section=section,id=se.id}
        if coop_net and coop_net.hide_put then coop_net.hide_put(se.id) end -- COOP: dev160 hide_table_guest
'@
$n = $n.Replace("`r`n", "`n")
Plan-LiteralMultiIfInstalled $tableGuestFile 'pf_table_guest.script: hide_put for spawned guest props (edit 98)' 'COOP: dev160 hide_table_guest' $o $n

$alifeSrc  = Join-Path $GameDir 'gamedata\spawns\all.spawn'
$alifeDst  = Join-Path $GameDir 'gamedata\levels\pripyat_full\alife.spawn'
$alifeTodo = $false
if (Test-Path -LiteralPath $alifeSrc) {
    $sI = Get-Item -LiteralPath $alifeSrc
    $needCopy = $true
    if (Test-Path -LiteralPath $alifeDst) {
        $dI = Get-Item -LiteralPath $alifeDst
        if (($dI.Length -eq $sI.Length) -and ($dI.LastWriteTimeUtc -eq $sI.LastWriteTimeUtc)) { $needCopy = $false }
    }
    if (-not (Test-Path -LiteralPath (Split-Path -Parent $alifeDst))) {
        Write-Host '[WARN]    alife.spawn: the folder gamedata\levels\pripyat_full does not exist - not copied (is the mod installed?)'
        $needCopy = $false
    }
    if ($needCopy) {
        Write-Host ("[WILL]    alife.spawn: copy gamedata\spawns\all.spawn -> gamedata\levels\pripyat_full\alife.spawn (" + [int]($sI.Length / 1MB) + " MB, the A-Life of the server)")
        $alifeTodo = $true
    } else {
        Write-Host '[ALREADY] alife.spawn (the A-Life of the server)'
    }
} else {
    Write-Host '[WARN]    alife.spawn: gamedata\spawns\all.spawn not found - start the game once from the Kord launcher and run the updater again (without alife.spawn the host has no A-Life)'
}

Write-Host ''
if ($problems -gt 0) {
    Write-Host "NOTHING CHANGED: $problems problem(s) above. Wrong mod version or files already edited by hand?"
    exit 1
}
if (($pending.Count -eq 0) -and (-not $alifeTodo)) {
    Write-Host 'Nothing to do: every edit is already applied.'
    exit 0
}
if ($DryRun) {
    Write-Host "DRY RUN: $($pending.Count) file(s) would be changed, nothing written."
    exit 0
}

foreach ($f in @($pending.Keys)) {
    $bak = "$f.bak_coop"
    if ((Test-Path -LiteralPath $f) -and -not (Test-Path -LiteralPath $bak)) { Copy-Item -LiteralPath $f -Destination $bak }
    [System.IO.File]::WriteAllBytes($f, $enc.GetBytes($pending[$f]))
    Write-Host "[DONE]    $f"
}
if ($alifeTodo) {
    try {
        Copy-Item -LiteralPath $alifeSrc -Destination $alifeDst -Force
        (Get-Item -LiteralPath $alifeDst).LastWriteTimeUtc = (Get-Item -LiteralPath $alifeSrc).LastWriteTimeUtc
        Write-Host "[DONE]    $alifeDst"
    } catch {
        Write-Host ("[WARN]    alife.spawn was not copied (is the game running?): " + $_.Exception.Message)
    }
}
Write-Host ''
Write-Host "DONE: $($pending.Count) file(s) patched. Backups: *.bak_coop next to each file."
exit 0
