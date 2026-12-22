import bpy
R="C:/Users/Themo/Documents/ModelKit-Paradise-humanoid2/source/ronin/"
bpy.ops.wm.open_mainfile(filepath=R+"fixed_body.blend")
for n in ("grip_katana","grip_wakizashi","ronin_source"): bpy.data.objects.remove(bpy.data.objects[n])
bpy.ops.wm.save_as_mainfile(filepath=R+"body.blend")
