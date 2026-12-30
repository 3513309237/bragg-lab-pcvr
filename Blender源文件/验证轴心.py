"""Coded in Godot metres, convert +Y up to Blender +Z up. Exports a calibration part."""
from pathlib import Path
import bpy
out=Path(__file__).resolve().parents[1]/'工程'/'assets'/'models'
out.mkdir(parents=True,exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.mesh.primitive_cube_add(size=1, location=(.25,0,0))
m=bpy.context.object
m.name='Gauge'
m.dimensions=(.50,.08,.12)
bpy.ops.object.transform_apply(location=True, rotation=True, scale=True)
mat=bpy.data.materials.new('STEEL_PROBE')
mat.use_nodes=True
bs=mat.node_tree.nodes.get('Principled BSDF')
bs.inputs['Metallic'].default_value=.72
bs.inputs['Roughness'].default_value=.29
m.data.materials.append(mat)
bpy.ops.export_scene.gltf(filepath=str(out/'PivotCheck.glb'),export_yup=True,export_format='GLB')
print('PIVOT_PROBE_EXPORTED',out)
