# make_coop_pack.ps1
# Collects our coop files from the working fork into one folder that can be copied to a test machine.
# ASCII only. Run with the game closed.
#   powershell -ExecutionPolicy Bypass -File make_coop_pack.ps1
# Result: <Out>\game\...  (files for the game folder), apply_coop_patch.ps1, install_coop.ps1,
#         install_coop.bat, FILES.txt (sizes and checksums).
# The pack contains DLLs and level.game built on top of the mod: for closed tests only, do not publish.

param(
    [string]$Fork = 'B:\Games\CoP FORK\Chronicles of Pripyat 4.26 IX-Ray',
    [string]$Out  = 'B:\dev\coop-out\coop-pack'
)

$ErrorActionPreference = 'Stop'

$rel = @(
    'bin\xrGame.dll',
    # COOP: exports g_script_errors_nonfatal (pure client logs Lua errors); must match xrGame.dll
    'bin\xrScripts.dll',
    'bin\xrNetServer.dll',
    'gamedata\scripts\mp_game_cl.script',
    'gamedata\configs\mp\fmp_respawn_items.ltx',
    'gamedata\levels\pripyat_full\level.game',
    # COOP: local-player actor binder (watch, exo HUD, solo update callbacks) + its config
    'gamedata\scripts\coop_actor.script',
    # COOP: down10 -- our crawl animations only (xrGame adds them to the player model); the animation files of the game are NOT shipped
    'gamedata\meshes\actors\coop_crawl.omf',
    # 'gamedata\scripts\coop_winter.script', # COOP: winter adapters are postponed (install patch_coop_winter1.ps1 first, then uncomment)
    # COOP: Lua channel host <-> client (stash marks, tips, box search); used by the patched pf_dynamic_stashes.script (apply_coop_patch.ps1, edit 9)
    'gamedata\scripts\coop_net.script',
    # COOP: shared encyclopedia of the group (created by apply_coop_patch.ps1, edit 43)
    'gamedata\scripts\coop_enc.script',
    # COOP: furniture edit sync host -> clients (furnpose1, H4)
    'gamedata\scripts\coop_furn.script',
    # COOP: settings of the co-op mod kept in userdata\coop_settings.txt (furnghost3)
    'gamedata\scripts\coop_settings.script',
    # COOP: furniture state mirror host <-> clients (furnstate1, H4)
    'gamedata\scripts\coop_furnstate.script',
    # COOP: shared TV playback (tvsync1)
    'gamedata\scripts\coop_tvsync.script',
    # COOP: one car radio for everybody (carradio1)
    'gamedata\scripts\coop_carradio.script',
    'gamedata\scripts\coop_cook.script',
    'gamedata\scripts\coop_bench.script',
    'gamedata\scripts\coop_sleep.script',
    # COOP: service window and refuelling of a CLIENT done through the host (svc1, svc2, fuel1; coop_carsvc.script)
    'gamedata\scripts\coop_carsvc.script',
    'gamedata\configs\mod_system_coop_actor.ltx',
    'gamedata\configs\mod_system_coop_seats.ltx',
    'gamedata\configs\mod_system_coop_rpg7.ltx',
    # COOP: registers pripyat_full on the PDA map outside single player
    'gamedata\configs\mod_game_coopmap.ltx',
    # COOP: tab "Cooperative" of the options window + nicks of the players (patch_nametags1.ps1; the texts coop_opt_* are in zz_pf_coop_messages.xml below)
    'gamedata\scripts\coop_options.script',
    'gamedata\scripts\coop_sim.script',
    # COOP: respawn protection near all players + random respawn_time (respawn1, respawn2)
    'gamedata\scripts\coop_respawn.script',
    # COOP: saves of the co-op world: player records in the save file, snapshots, join logic (Lua part + its mod_script registration; rec3, rec4a2)
    'gamedata\scripts\coop_saves.script',
    'gamedata\configs\mod_script_zz_coop_saves.ltx',
    # COOP: irc1 (K0): the IRC chat switches to our own channel in coop (script + autoload + the channel settings; hook lines in coop_actor.script)
    'gamedata\scripts\coop_irc.script',
    'gamedata\configs\mod_script_zz_coop_irc.ltx',
    'gamedata\configs\coop_irc.ltx',
    'gamedata\scripts\coop_stats.script',
    'gamedata\scripts\coop_talk.script', # COOP: talk1 -- the dialog with a story NPC for all players
    'gamedata\scripts\coop_pmenu.script', # COOP: pmenu1 -- radial menu on another player (F): give money, help, gear
    'gamedata\scripts\coop_swap.script', # COOP: swap1 -- exchange of backpack items between two players (radial menu: give gear)
    'gamedata\scripts\coop_task.script', # COOP: tasks1 -- the tasks of the host are common for all players (with the map marks)
    'gamedata\scripts\coop_skad.script', # COOP: skad9 -- the Skadovsk story for every player (pelengators, gear, health floor, models)
    'gamedata\configs\mod_script_zz_coop_stats.ltx',
    'gamedata\configs\ui\coop_options.xml',
    'gamedata\configs\mod_system_coop_fonts.ltx',
    'gamedata\configs\mod_script_zz_coop_options.ltx',
    # COOP: icon of the other players on the mini-map (patch_minimap2.ps1)
    'gamedata\configs\ui\mod_map_spots_16_coop.xml',
    # COOP: pf_guardian_compass_buffs.script (game_object == fixed, compare by id) is NOT shipped any more: since dev.138 it is Cord's file in ixr_addons\zz_main, patched by apply_coop_patch.ps1 (edit 46)
    # COOP: own addon folder (dev.138): the launcher deletes old addon folders including addon.init, and a folder without addon.init is not loaded by the engine
    'ixr_addons\zzzz_coop\addon.init',
    # COOP: main menu coop window (the button itself is added by apply_coop_patch.ps1, edit 8)
    'ixr_addons\zzzz_coop\scripts\ui_coop_menu.script',
    'ixr_addons\zzzz_coop\scripts\ui_coop_save.script', # COOP: Save window of the coop host (savebtn1)
    'ixr_addons\zzzz_coop\scripts\ui_coop_load.script', # COOP: Load window of the coop host (layoutfix1)
    'ixr_addons\zzzz_coop\configs\ui\ui_mm_coop.xml',
    'ixr_addons\zzzz_coop\configs\ui\ui_mm_coop_16.xml',
    'ixr_addons\zzzz_coop\configs\text\rus\zz_pf_coop_menu.xml',
    'ixr_addons\zzzz_coop\configs\text\eng\zz_pf_coop_menu.xml',
    # COOP: own background textures of the coop window (coopui2; made by coopui2_tex.py from the solo load window textures) + their description
    'ixr_addons\zzzz_coop\textures\ui\ui_pf_coop_4.dds',
    'ixr_addons\zzzz_coop\textures\ui\ui_pf_coop_16.dds',
    'ixr_addons\zzzz_coop\configs\ui\textures_descr\ui_pf_coop.xml',
    # COOP: texts of the group journey (ids coop_pf_*, apply_coop_patch.ps1 edit 42 puts the ids into the scripts of Cord)
    'ixr_addons\zzzz_coop\configs\text\rus\zz_pf_coop_messages.xml',
    'ixr_addons\zzzz_coop\configs\text\eng\zz_pf_coop_messages.xml',
    # COOP: pmenu1 -- radial menu on another player: windows, icons (made by mkicons.py), texts
    'ixr_addons\zzzz_coop\configs\ui\ui_coop_pmenu.xml',
    'ixr_addons\zzzz_coop\configs\ui\ui_coop_pmenu_16.xml',
    'ixr_addons\zzzz_coop\configs\ui\textures_descr\ui_coop_pmenu.xml',
    'ixr_addons\zzzz_coop\textures\ui\ui_coop_pmenu.dds',
    'ixr_addons\zzzz_coop\configs\text\rus\zz_pf_coop_pmenu.xml',
    'ixr_addons\zzzz_coop\configs\text\eng\zz_pf_coop_pmenu.xml'
)

$miss = @($rel | Where-Object { -not (Test-Path -LiteralPath (Join-Path $Fork $_)) })
if ($miss.Count -gt 0) {
    Write-Host "STOP: missing in the fork: $($miss -join ', ')" -ForegroundColor Red
    exit 1
}
foreach ($n in 'apply_coop_patch.ps1', 'install_coop.ps1', 'install_coop.bat') {
    if (-not (Test-Path -LiteralPath (Join-Path $PSScriptRoot $n))) {
        Write-Host "STOP: $n not found next to this script" -ForegroundColor Red
        exit 1
    }
}
if (-not $Out.EndsWith('coop-pack')) {
    Write-Host "STOP: -Out must end with 'coop-pack' (safety: that folder is wiped and rebuilt)" -ForegroundColor Red
    exit 1
}

if (Test-Path -LiteralPath $Out) { Remove-Item -LiteralPath $Out -Recurse -Force }
New-Item -ItemType Directory -Path (Join-Path $Out 'game') -Force | Out-Null

foreach ($r in $rel) {
    $dst = Join-Path (Join-Path $Out 'game') $r
    New-Item -ItemType Directory -Path (Split-Path $dst) -Force | Out-Null
    Copy-Item -LiteralPath (Join-Path $Fork $r) -Destination $dst
}
foreach ($n in 'apply_coop_patch.ps1', 'install_coop.ps1', 'install_coop.bat') {
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot $n) -Destination $Out
}

$lines = @(Get-ChildItem -LiteralPath $Out -Recurse -File | ForEach-Object {
    $h = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash.Substring(0, 16)
    '{0}  {1,12}  {2}' -f $h, $_.Length, $_.FullName.Substring($Out.Length + 1)
})
Set-Content -LiteralPath (Join-Path $Out 'FILES.txt') -Value $lines -Encoding ASCII

Write-Host ''
$lines | ForEach-Object { Write-Host $_ }
Write-Host ''
Write-Host "DONE: pack is in $Out" -ForegroundColor Green
exit 0
