$ErrorActionPreference = 'Stop'
$projectDirectory = (Resolve-Path (Join-Path $PSScriptRoot '../..')).Path
$engineDirectory = (Resolve-Path (Join-Path $projectDirectory '..')).Path
$blenderEngine = Join-Path $engineDirectory 'tools/blender-4.5.14-windows-x64/blender.exe'
$godotEngine = Join-Path $engineDirectory 'Godot_v4.7.2-stable_win64_console.exe'
if (-not (Test-Path -LiteralPath $blenderEngine)) { throw 'The pinned portable Blender installation is missing.' }
foreach ($scriptName in @('test_source_guard.py','build_d201.py','build_campus_student.py','build_tunnel_portals.py','build_taihu_athletics.py','build_taihu_chem_c.py','build_middle_sports.py','build_hightech_living.py','build_hightech_academic.py','build_hightech_landmarks.py','build_middle_academic.py','build_west_campus.py','build_south_campus.py','build_north_campus.py','build_east_buildings_v2.py','assemble_hightech_campus.py','assemble_middle_campus.py')) {
    & $blenderEngine --background --factory-startup --python-exit-code 1 --python (Join-Path $PSScriptRoot $scriptName)
    if ($LASTEXITCODE -ne 0) { throw "Blender stopped at $scriptName. Hand-edited sources are never overwritten." }
}
foreach ($campusRegion in @('west','south','north','east')) {
    & $blenderEngine --background --factory-startup --python-exit-code 1 --python (Join-Path $PSScriptRoot 'assemble_campus_extension.py') -- --region $campusRegion
    if ($LASTEXITCODE -ne 0) { throw "Landscape assembly failed: $campusRegion" }
}
foreach ($scriptName in @('validate_sources.py','validate_expansion_sources.py','verify_tunnel_ground.py')) {
    & $blenderEngine --background --factory-startup --python-exit-code 1 --python (Join-Path $PSScriptRoot $scriptName)
    if ($LASTEXITCODE -ne 0) { throw "Source verification failed: $scriptName" }
}
& python (Join-Path $projectDirectory 'tools/audit_campus_landscape.py') hightech middle west south north east --strict --include-trees
if ($LASTEXITCODE -ne 0) { throw 'Landscape geometry conflicts remain; inspect the authored routes.' }
& python (Join-Path $projectDirectory 'tools/check_east_shore_reference.py')
if ($LASTEXITCODE -ne 0) { throw 'East lake reference registration or runtime export is stale.' }
foreach ($scriptName in @('check_reference_tree_inventory.py','check_south_sports_runtime.py')) {
    & python (Join-Path $projectDirectory "tools/$scriptName")
    if ($LASTEXITCODE -ne 0) { throw "Reference-to-gameplay registration failed: $scriptName" }
}
foreach ($cacheScript in @('build_field_fixture_collisions.py','build_campus_walk_graph.py')) {
    & python (Join-Path $projectDirectory "tools/$cacheScript")
    if ($LASTEXITCODE -ne 0) { throw "Failed to rebuild pedestrian data: $cacheScript" }
}
& $godotEngine --headless --path $projectDirectory --editor --import
if ($LASTEXITCODE -ne 0) { throw 'Godot import failed.' }
foreach ($scene in @('res://tools/test_blender_pixel.tscn','res://tools/test_native_student.tscn','res://tools/test_campus_walk_lenses.tscn','res://tools/test_east_lake_walks.tscn','res://tools/test_blender_hightech.tscn','res://tools/test_blender_campuses.tscn','res://tools/test_blender_integration.tscn','res://tools/test_blender_playable.tscn','res://tools/test_tunnel_portals.tscn','res://tools/test_school_song_local.tscn','res://tools/test_taihu_athletics.tscn','res://tools/test_taihu_chem_c.tscn','res://tools/test_field_fixture_collisions.tscn','res://tools/test_campus_directory.tscn')) {
    & $godotEngine --headless --path $projectDirectory $scene
    if ($LASTEXITCODE -ne 0) { throw "Verification failed: $scene" }
}
& $godotEngine --headless --path $projectDirectory res://tools/test_follow_camera.tscn
if ($LASTEXITCODE -ne 0) { throw 'Perspective camera/input regression.' }
& $godotEngine --headless --fixed-fps 60 --path $projectDirectory res://tools/test_six_campus_views.tscn
if ($LASTEXITCODE -ne 0) { throw 'Campus entry, transit view or atlas framing regression.' }
& $godotEngine --headless --path $projectDirectory res://tools/test_campus_walk_routes.tscn -- --trace
if ($LASTEXITCODE -ne 0) { throw 'Pedestrian route verification failed.' }
& python (Join-Path $projectDirectory 'tools/check_campus_walk_traces.py')
if ($LASTEXITCODE -ne 0) { throw 'A walking route intersects a blocked area.' }
