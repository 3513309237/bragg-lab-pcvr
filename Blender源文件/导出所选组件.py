"""Export edited collections from the native assembly at pivot-local origins.
Run in a separate Blender background process with --python-exit-code 7.
After '--' pass a NEW output directory followed by names such as Detector Handwheel.
"""
import bpy, json, sys, hashlib
from pathlib import Path
from mathutils import Matrix
from math import isfinite

argv = sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else []
if len(argv) < 2 or not bpy.data.filepath:
    raise ValueError("Open a .blend, then pass -- <new directory> <collection> [<collection> ...] or -- <new directory> ALL")
out = Path(argv[0]).resolve()
manifest = json.loads((Path(__file__).parent/'模型清单.json').read_text(encoding='utf-8-sig'))
requested = list(manifest) if argv[1:]==['ALL'] else list(dict.fromkeys(argv[1:]))
if not requested or any(name not in manifest for name in requested):
    raise ValueError("Unknown collection. Choose from "+', '.join(manifest))
if out.exists():
    raise FileExistsError("Use a new output folder. Existing files are never replaced: "+str(out))
out.mkdir(parents=True)
original = Path(bpy.data.filepath)
report = {'native':original.name, 'sha256':hashlib.sha256(original.read_bytes()).hexdigest(), 'groups':{}}
for name in requested:
    coll = bpy.data.collections[name]
    pivot = coll.all_objects.get(name+'__Datum')
    if pivot is None or pivot.parent or pivot.type != 'EMPTY':
        raise ValueError("Missing independent datum: "+name)
    pieces = [m for m in coll.all_objects if m!=pivot]
    members = set(pivot.children_recursive)
    if any(m not in members for m in pieces):
        raise ValueError("Keep every mesh parented to "+pivot.name)
    meshes = [m for m in pieces if m.type=='MESH']
    if not meshes or any(not all(isfinite(c) for v in m.data.vertices for c in v.co) or m.data.validate(verbose=True) for m in meshes):
        raise ValueError("Invalid mesh in "+name)
    pose = pivot.matrix_world.copy()
    try:
        bpy.ops.object.select_all(action='DESELECT')
        pivot.matrix_world = Matrix.Identity(4)
        bpy.context.view_layer.update()
        for item in [pivot]+pieces:
            item.select_set(True)
            if not item.select_get():
                raise ValueError("Part is hidden or locked: "+item.name)
        bpy.context.view_layer.objects.active = pivot
        path = out/(name+'.glb')
        status=bpy.ops.export_scene.gltf(filepath=str(path), export_format='GLB',export_yup=True,
            use_selection=True,export_cameras=False,export_lights=False,export_animations=False,export_extras=False)
        if 'FINISHED' not in status or not path.is_file():
            raise RuntimeError("Failed to export "+name)
        report['groups'][name]={'objects':len(meshes),'triangles':sum(len(p.vertices)-2 for m in meshes for p in m.data.polygons),
            'sha256':hashlib.sha256(path.read_bytes()).hexdigest().upper(),
            'blenderDatum':[[v for v in row] for row in pose]}
    finally:
        pivot.matrix_world = pose
        bpy.context.view_layer.update()
(out/'组件清单.json').write_text(json.dumps(report,indent=2,ensure_ascii=False),encoding='utf-8')
print('LOCAL_ORIGIN_EXPORT',len(report['groups']),'models;',sum(g['triangles'] for g in report['groups'].values()),'triangles')
