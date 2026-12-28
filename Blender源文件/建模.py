"""晶面之间 · V1.4 | Original XRD teaching rig, PBR laboratory and hardware.
Run via Blender background mode. All modelling coordinates are Godot metres (Y up).
Factory state is isolated. The .blend retains functional collections and named parts.
"""
import bpy, bmesh, math, json, sys
from math import pi, sin, cos
from mathutils import Vector, Matrix
from pathlib import Path
from functools import lru_cache
ROOT=Path(__file__).resolve().parent
OUT=ROOT.parent/'工程'/'assets'/'models'
OUT.mkdir(parents=True,exist_ok=True)
bpy.ops.wm.read_factory_settings(use_empty=True)
scene=bpy.context.scene
scene.unit_settings.system='METRIC'
scene.unit_settings.scale_length=1
bpy.context.preferences.filepaths.save_version=0
TAU=2*pi
WHITE='PowderWhite'; PEARL='Pearl'; BLACK='Rubber'; G='Graphite'; S='BrushedSteel'; CH='Chrome'; T='Turquoise'; P='Ink'; GOLD='Brass'; LIGHT='Lamp'; LED='Ready'; AMBER='Amber'; WALL='Porcelain'; MT='Mist';DARK='Midnight';O='Oak';C='CoolGrey'
def col(hex):
    def linear(a):
        a=a/255
        return a/12.92 if a<=.04045 else ((a+.055)/1.055)**2.4
    return tuple(linear(v) for v in bytes.fromhex(hex))+(1.,)
mats={}
def material(name,hex,metal=0.,rough=.46,emit=0.,alpha=1.):
    m=bpy.data.materials.new(name);m.use_nodes=True
    c=col(hex);m.diffuse_color=(*c[:3],alpha)
    bs=m.node_tree.nodes.get('Principled BSDF')
    bs.inputs['Base Color'].default_value=c
    bs.inputs['Metallic'].default_value=metal
    bs.inputs['Roughness'].default_value=rough
    if emit:
        bs.inputs['Emission Color'].default_value=c
        bs.inputs['Emission Strength'].default_value=emit
    if alpha<1:
        bs.inputs['Alpha'].default_value=alpha
        m.surface_render_method='BLENDED'
        m.use_backface_culling=True
    mats[name]=m
for p in [(WHITE,'edf1f4',.085,.32),(PEARL,'c5d3da',.28,.34),(BLACK,'121b24',0,.78),(G,'2b3b49',.26,.38),(S,'b4c2ca',.70,.37),(CH,'d1dae0',.86,.19),(T,'008b8b',.32,.29),(P,'194759',.3,.34),(GOLD,'d9943a',.70,.27),(LIGHT,'effbff',.01,.31,1.05),(LED,'46f4c7',.01,.25,.8),(AMBER,'ffb235',.05,.32,.36),(WALL,'edf3f6',.02,.57),(MT,'d0dde3',.05,.48),(DARK,'132838',.04,.47),(O,'ac8155',0,.59),(C,'718592',.3,.34),('Glass','78a6b6',.08,.13,0.,.11),('Crystal','3ec7db',.18,.18,.18,.38),('Tint','85d2da',.06,.15,0.,.20),('Shadow','101f2b',0,.68),('Blue','1384aa',.12,.32),('Frost','d8ecf1',.10,.26),('Red','d84a37',.15,.37),('Screen','102436',.01,.51,.25),('Sky','c5dfee',0,.92,.5),('Leaves','6b9985',0,.75),('LeavesDark','477567',0,.80),('Exterior','819daf',.06,.65),('Windows','658498',.24,.33),('Label','96b3b8',.05,.56)]:
    material(*p)
def xyz(v):return (v[0],-v[2],v[1])
packages={}
parts={}
anchor=(0,0,0)
group_name=None
def start(name,position=(0,0,0)):
    global parts,anchor,group_name
    parts={};anchor=position;group_name=name
def finish():
    bundle=bpy.data.collections.new(group_name)
    scene.collection.children.link(bundle)
    pivot=bpy.data.objects.new(group_name+'__Datum',None)
    bundle.objects.link(pivot)
    pivot.empty_display_type='PLAIN_AXES'
    pivot.empty_display_size=.12
    objs=[]
    for (part,mat),geo in parts.items():
        verts,faces,smooth=geo
        # The three local assemblies share a +Z rotary axis in Godot. The
        # uniform 0.80 shrink keeps the head, harness and annulus inside the hood.
        if group_name in ('Goniometer','SampleStage','Detector'):
            verts=[(.8*x,-.8*z,.8*y) for x,y,z in verts]
        me=bpy.data.meshes.new(group_name+'_'+part+'_'+mat)
        me.from_pydata(verts,[],faces)
        me.update()
        if me.validate(verbose=True):
            raise ValueError("Invalid mesh: "+me.name)
        me.materials.append(mats[mat])
        if smooth:
            for n in smooth:me.polygons[n].use_smooth=True
        obj=bpy.data.objects.new(me.name,me)
        obj.parent=pivot
        bundle.objects.link(obj)
        objs.append(obj)
    packages[group_name]=(pivot,objs,anchor)
def push(part,mat,verts,faces,smooth=()):
    vs,fs,sm=parts.setdefault((part,mat),([],[],[]))
    n=len(vs);k=len(fs)
    vs.extend(xyz(v) for v in verts)
    fs.extend(tuple(idx+n for idx in f) for f in faces)
    sm.extend(k+i for i in smooth)
def basis(axis):
    if axis=='x':return (Vector((0,1,0)),Vector((0,0,1)),Vector((1,0,0)))
    if axis=='y':return (Vector((0,0,1)),Vector((1,0,0)),Vector((0,1,0)))
    if axis=='z':return (Vector((1,0,0)),Vector((0,1,0)),Vector((0,0,1)))
    n=Vector(axis).normalized()
    a=Vector((0,1,0) if abs(n.y)<.97 else (1,0,0)).cross(n).normalized()
    return (a,n.cross(a),n)
@lru_cache(None)
def rounded(dims,bevel,segments):
    bm=bmesh.new()
    bmesh.ops.create_cube(bm,size=1)
    for v in bm.verts:
        v.co.x*=dims[0];v.co.y*=dims[1];v.co.z*=dims[2]
    if bevel>0:
        bmesh.ops.bevel(bm, geom=list(bm.edges),offset=min(bevel,min(dims)*.48),segments=segments,profile=.5,affect='EDGES')
    bm.verts.index_update();bm.faces.index_update()
    verts=[v.co.copy() for v in bm.verts]
    faces=[tuple(v.index for v in f.verts) for f in bm.faces]
    bm.free()
    return verts,faces
def box(part,pos,size,mat,b=0.,rot=None,seg=3):
    v,f=rounded(tuple(size),b,seg)
    t=Vector(pos)
    if rot:
        r=Matrix.Rotation(rot[1],3,rot[0].upper())
        push(part,mat,[t+r@q for q in v],f)
    else:push(part,mat,[t+q for q in v],f)
def profile(part,pos,pairs,mat,axis='y',n=48,closed=False,smooth=True):
    o=Vector(pos);a,b,c=basis(axis)
    v=[];f=[];sm=[]
    for r,h in pairs:
        v.extend(o+c*h+(a*cos(i*TAU/n)+b*sin(i*TAU/n))*r for i in range(n))
    for j in range(len(pairs) if closed else len(pairs)-1):
        m=(j+1)%len(pairs)
        for i in range(n):
            k=(i+1)%n
            if smooth and abs(pairs[j][1]-pairs[m][1])>.00001:sm.append(len(f))
            f.append((j*n+i,j*n+k,m*n+k,m*n+i))
    if not closed:f.extend([tuple(range(n-1,-1,-1)),tuple(range(len(v)-n,len(v)))])
    push(part,mat,v,f,sm)
def cyl(part,pos,r,h,mat,axis='y',n=48,b=.0015):
    b=min(b,h*.39,r*.35)
    rings=[(r-b,-h/2),(r,-h/2+b),(r,h/2-b),(r-b,h/2)] if b>0 else [(r,-h/2),(r,h/2)]
    profile(part,pos,rings,mat,axis,n,smooth=n>10)
def ring(part,pos,r,inner,h,mat,axis='y',n=96,b=.001):
    b=min(b,(r-inner)*.25,h*.3)
    profile(part,pos,[(r-b,-h/2),(r,-h/2+b),(r,h/2-b),(r-b,h/2),(inner+b,h/2),(inner,h/2-b),(inner,-h/2+b),(inner+b,-h/2)],mat,axis,n,True)
def tube(part,pos,r,r0,mat,axis='z',n=96,m=14):
    profile(part,pos,[(r+r0*cos(i*TAU/m),r0*sin(i*TAU/m)) for i in range(m)],mat,axis,n,True)
def cable(part,coords,r,mat,n=12):
    pts=[Vector(p) for p in coords]
    for j in range(3):
        pts=[pts[0]]+[a.lerp(b,u) for a,b in zip(pts,pts[1:]) for u in [.25,.75]]+[pts[-1]]
    v=[];f=[];a=None
    for i,pt in enumerate(pts):
        d=(pts[min(i+1,len(pts)-1)]-pts[max(i-1,0)]).normalized()
        if a==None:a=basis(d)[0]
        a=(a-d*d.dot(a)).normalized(); b=d.cross(a)
        v.extend(pt+r*(a*cos(j*TAU/n)+b*sin(j*TAU/n)) for j in range(n))
        if i>0:
            for j in range(n):
                k=(j+1)%n
                f.append(((i-1)*n+j,(i-1)*n+k,i*n+k,i*n+j))
    push(part,mat,v,f,range(len(f)))
def screw(part,pos,axis='z',size=.006):
    cyl(part,pos,size,size*.55,CH,axis,16,size*.10)
    cyl(part,Vector(pos)+basis(axis)[2]*(size*.30),size*.46,.0007,G,axis,6,0)
def radial(part,r,y,num,mat,w,depth,length):
    for j in range(num):
        t=TAU*j/num
        box(part,(r*cos(t),y,-r*sin(t)),(length,depth,w),mat,0,('y',t))
def tri(part,points,mat):
    # 图标朝向机柜正面。反向重复面会在 glTF 导出时触发网格修复。
    push(part,mat,points,[(0,1,2)])
# Vertical X-Y optics. World centre (0,1.345,-1.04), horizontal source and coaxial theta/2theta.
start('Source',(-.667,1.345,-1.04))
box('Pedestal',(-.012,-.367,0),(.389,.112,.283),PEARL,.012)
box('PedestalStripe',(-.012,-.345,.141),(.363,.01,.004),T,.001)
box('Adjuster',(-.012,-.308,0),(.368,.012,.246),BLACK,.003)
for x in [-.124,.1]:screw('FootScrew',(x,-.387,.144),'z',.008)
box('Foot',(-.012,-.28,0),(.434,.051,.308),G,.012)
box('Carriage',(-.03,-.188,0),(.261,.16,.22),S,.011)
box('Carriage',(-.032,-.184,.108),(.233,.093,.011),P,.004)
for i in range(8):box('RearFins',(-.139+i*.03,-.189,.115),(.016,.054,.004),C,.001)
box('Tube',(-.041,.006,0),(.356,.268,.268),WHITE,.032,seg=6)
box('Skirt',(-.063,-.043,0),(.32,.167,.274),P,.018)
box('RearCap',(-.209,.005,0),(.043,.246,.259),G,.015)
box('Cap',(.131,.004,0),(.031,.247,.25),S,.011)
for i in range(15):box('Vents',(-.168+i*.014,-.054,.139),(.006,.085,.005),BLACK,.002)
for sign in [-1,1]:
    for y in [.102,-.102]:screw('TubeFixings',(.053*sign-.085,y,.136))
box('Band',(-.046,.036,.134),(.306,.019,.009),T,.004)
box('Status',(.058,-.055,.14),(.043,.082,.008),G,.003)
for j,m in enumerate([LED,AMBER,C]):cyl('Indicator',(.058,-.031-.022*j,.145),.006,.003,m,'z',18)
for x,r,h,k in [(.15,.101,.025,BLACK),(.178,.091,.045,C),(.208,.079,.029,S),(.23,.064,.022,G),(.248,.051,.017,GOLD),(.268,.037,.028,S),(.292,.033,.023,G),(.309,.026,.009,CH)]:
    cyl('Collimator',(x,0,0),r,h,k,'x',64,.003)
for j in range(6):ring('Cooling',(.159+.007*j,0,0),.098,.088,.003,G,'x',48)
for side in [-1,1]:box('Outlet',(.316,0,.013*side),(.007,.045,.019),BLACK,.001)
for j in [-1,1]:
    cable('FeedCable',[(-.096+j*.023,-.02,-.128),(-.108+j*.026,-.039,-.27),(-.132+j*.026,-.171,-.354),(-.091+j*.026,-.278,-.441),(-.067+j*.028,-.283,-.595),(-.03+j*.028,-.214,-.754),(-.032+j*.028,-.214,-.842)],.01,G)
finish()

start('Goniometer',(0,1.345,-1.2864))
for y,r,h,k in [(.017,.381,.032,G),(.04,.37,.016,S),(.058,.359,.022,PEARL),(.075,.353,.014,CH),(.086,.334,.012,WHITE),(.094,.261,.012,G),(.105,.249,.013,S),(.119,.22,.017,T),(.131,.215,.008,G),(.146,.138,.021,CH)]:
    cyl('Bearing',(0,y,0),r,h,k,'y',128,.0022)
# Real bores keep the fixed rotary housing clear of its moving spindle.
ring('Bearing',(0,.165,0),.110,.079,.019,BLACK,'y',128,.0016)
ring('ScaleTrack',(0,.094,0),.336,.273,.003,S)
ring('OuterLip',(0,.093,0),.344,.337,.005,G)
ring('Index',(0,.104,0),.254,.25,.004,BLACK)
for i in range(360):
    a=math.radians(i)
    l=.038 if i%10==0 else .027 if i%5==0 else .013
    box('Ticks',((.334-l/2)*cos(a),.096,-(.334-l/2)*sin(a)),(l,.001,.0028 if i%5==0 else .0012),GOLD if i%30==0 else G,0,('y',a))
for j in range(20):
    a=TAU*j/20
    screw('BearingBolts',(.237*cos(a),.113,-.237*sin(a)),'y',.007)
for s in [-1,1]:
    box('SlitBlade',(-.331,.308,s*.028),(.015,.113,.047),G,.002)
    box('SlitEdge',(-.32,.308,s*.016),(.007,.098,.022),S,.0007)
box('SlitBase',(-.331,.25,0),(.041,.017,.129),G,.002)
box('SlitBase',(-.331,.164,0),(.044,.155,.043),S,.003)
box('SlitTop',(-.331,.368,0),(.04,.014,.119),S,.002)
finish()

start('SampleStage',(0,1.345,-1.04))
cyl('Spindle',(0,-.101,0),.078,.079,S,b=.005)
cyl('Spindle',(0,-.07,0),.106,.024,G,b=.004)
cyl('Chuck',(0,-.052,0),.135,.017,T,b=.003)
box('Carrier',(0,-.036,0),(.224,.018,.145),CH,.005)
for s in [-1,1]:
    box('Clamp',(.097*s,-.021,.012),(.026,.025,.11),G,.004)
    screw('ClampScrew',(.097*s,-.006,.038),'y')
    box('Jaw',(.105*s,.012,.029),(.013,.063,.07),S,.003)
# Open chuck. Only the separately handled cassette supplies the crystal itself.
for sign in [-1,1]:
    box('Seat',(.086*sign,-.022,-.043),(.015,.009,.032),BLACK,.0015)
finish()

start('Detector',(0,1.345,-1.04))
box('Bridge',(.444,-.142,0),(.60,.032,.111),G,.009)
box('Rail',(.454,-.122,0),(.574,.009,.092),S,.003)
for sign in [-1,1]:box('Rail',(.476,-.113,.037*sign),(.523,.009,.012),CH,.002)
box('DetectorBracket',(.694,-.081,0),(.144,.077,.116),C,.009)
box('ReceivingSlit',(.48,-.054,0),(.059,.017,.12),G,.005)
for s in [-1,1]:
    box('ReceivingSlit',(.478,0,s*.027),(.014,.092,.042),BLACK,.001)
    box('ReceivingSlit',(.471,0,s*.03),(.004,.089,.043),S,.001)
    screw('Fixings',(.48,-.041,s*.04),'y',.005)
box('SlitHolder',(.488,-.081,0),(.031,.071,.066),S,.004)
for x,r,h,m in [(.498,.041,.022,G),(.52,.052,.027,CH),(.546,.066,.027,G),(.572,.08,.022,GOLD),(.587,.091,.012,BLACK),(.677,.092,.17,P),(.765,.098,.02,S),(.795,.094,.042,G),(.826,.083,.024,PEARL),(.841,.061,.009,BLACK)]:
    cyl('DetectorHead',(x,0,0),r,h,m,'x',72,.003)
for j in range(10):ring('Fins',(.604+j*.013,0,0),.099,.09,.006,T if j in [1,2,3] else G,'x',64,.001)
for j in range(6):
    a=j*TAU/6
    screw('Cover',(.838,.07*cos(a),.07*sin(a)),'x',.005)
box('Status',(.8,.092,0),(.03,.008,.072),LED,.004)
cable('Harness',[(.839,0,0),(.877,0,.001),(.883,-.044,.023),(.845,-.108,.058),(.786,-.145,.074),(.665,-.144,.072),(.462,-.144,.071),(.321,-.114,.061),(.267,-.118,.029)],.008,BLACK)
for j in range(4):box('Tie',(.39+j*.097,-.14,.063),(.012,.023,.032),S,.003)
finish()

start('Handwheel',(-.245,1.06,-.444))
tube('Grip',(0,0,0),.149,.021,BLACK,'z',128,20)
ring('InnerRim',(0,0,0),.138,.125,.025,S,'z',96,.0025)
ring('Accent',(0,0,.016),.141,.135,.009,T,'z',96)
ring('Bezel',(0,0,.019),.153,.149,.002,C,'z',128)
for j in range(72):
    a=TAU*j/72
    box('Knurl',(.167*sin(a),.167*cos(a),0),(.003,.006,.0135),G,.0012,('z',-a),2)
for j in range(3):
    a=TAU*j/3+.11
    box('Spoke',(.079*sin(a),.079*cos(a),0),(.032,.126,.017),S,.006,('z',-a))
    box('Recess',(.083*sin(a),.083*cos(a),.008),(.013,.088,.005),G,.002,('z',-a))
    screw('SpokeFix',(.116*sin(a),.116*cos(a),.012),'z',.004)
ring('Hub',(0,0,-.019),.039,.0268,.036,G,'z',96,.0015)
for z,r,h,m in [(.007,.038,.024,CH),(.021,.033,.009,P),(.027,.023,.004,BLACK),(.031,.013,.005,S)]:
    cyl('Hub',(0,0,z),r,h,m,'z',64)
box('Datum',(0,.146,.023),(.011,.04,.006),AMBER,.002)
cyl('Lever',(.117,-.072,.036),.013,.053,S,'z')
cyl('Lever',(.117,-.072,.067),.020,.052,G,'z',32,.006)
cyl('Lever',(.117,-.072,.095),.015,.006,AMBER,'z')
finish()

start('WheelBase',(-.245,1.06,-.444))
box('Bridge',(0,-.14,-.110),(.17,.297,.074),G,.018)
box('Bracket',(0,-.233,-.087),(.345,.047,.115),S,.008)
cyl('Mount',(0,0,-.082),.189,.055,G,'z',96,.007)
ring('StationaryRing',(0,0,-.05),.188,.171,.018,PEARL,'z',128,.002)
for j in range(100):
    a=TAU*j/100
    box('Marks',(.179*sin(a),.179*cos(a),-.040),(.0016,.013 if j%5==0 else .007,.001),P,0,('z',-a))
cyl('Shaft',(0,0,-.046),.026,.036,CH,'z')
finish()

start('Vernier',(.245,1.06,-.472))
for z,r,h,m in [(-.019,.056,.04,G),(.002,.055,.022,CH),(.016,.05,.011,T),(.024,.044,.009,P),(.030,.013,.006,S)]:
    cyl('Knob',(0,0,z),r,h,m,'z',72,.002)
for j in range(54):
    a=TAU*j/54
    box('Knurl',(.055*sin(a),.055*cos(a),-.008),(.0032,.004,.039),S,.0009,('z',-a),2)
for j in range(50):
    a=TAU*j/50
    box('Divisions',(.04*sin(a),.04*cos(a),.029),(.0014,.008 if j%5==0 else .004,.001),PEARL,0,('z',-a))
box('Datum',(0,.03,.031),(.005,.031,.004),AMBER,.001)
finish()
start('FineBase',(.245,1.06,-.472))
box('Body',(0,-.084,-.089),(.203,.300,.077),G,.016)
box('Foot',(0,-.229,-.087),(.26,.035,.136),S,.006)
ring('Shaft',(0,0,-.066),.074,.0575,.059,S,'z',96,.0015)
ring('Bezel',(0,0,-.037),.073,.059,.01,BLACK,'z')
for sign in [-1,1]:screw('FrontFix',(sign*.079,-.176,-.049),'z')
finish()

start('Chassis')
box('Plinth',(0,.081,-1.251),(1.818,.132,1.165),BLACK,.031)
box('Base',(0,.423,-1.262),(1.951,.749,1.303),G,.026)
for sign in [-1,1]:
    for z in [-.741,-1.762]:
        cyl('Pads',(.86*sign,.036,z),.075,.072,BLACK)
        cyl('Pads',(.86*sign,.066,z),.061,.021,S)
    box('SideShell',(.975*sign,.444,-1.255),(.065,.744,1.354),WHITE,.018)
    box('RearColumn',(.961*sign,1.508,-1.917),(.102,1.22,.112),PEARL,.017)
    box('FrontColumn',(.978*sign,1.494,-.618),(.072,1.181,.08),WHITE,.015)
    box('FrontTrace',(.978*sign,1.503,-.577),(.010,1.022,.004),T,.002)
    box('LowerRail',(.98*sign,.929,-1.252),(.074,.048,1.38),CH,.011)
    box('TopRail',(.98*sign,2.074,-1.252),(.076,.057,1.37),S,.01)
    for y in [.16,.734,1.069,1.686]:
        for z in [-.728,-1.791]:screw('SideBolts',(sign*1.009,y,z),Vector((sign,0,0)))
    for j in range(18):
        box('SideVents',(sign*1.009,.324,-1.76+j*.026),(.004,.285,.013),C,.001)
for j in range(4):
    x=(j-1.5)*.468
    box('Door',(x,.431,-.598),(.460,.663,.05),WHITE,.011)
    box('DoorPull',(x,.690,-.566),(.249,.027,.014),C,.005)
    box('DoorPull',(x,.688,-.558),(.229,.011,.005),BLACK,.002)
    if j!=2:
        for k in range(8):box('Vents',(x,.186+k*.017,-.57),(.296,.008,.01),C,.003,seg=2)
box('ServicePanel',(.234,.346,-.571),(.355,.363,.012),PEARL,.006)
for y in [.273,.362,.451]:
    box('ServicePanel',(.234,y,-.557),(.29,.063,.028),G,.006)
    for j in range(4):cyl('Ports',(.144+.056*j,y,-.54),.016,.013,BLACK,'z',24)
    cyl('Lamp',(.348,y,-.54),.008,.004,LED,'z',14)
box('InstrumentBed',(0,.832,-1.253),(1.994,.136,1.368),G,.024)
box('InstrumentBed',(0,.882,-1.25),(1.997,.063,1.364),PEARL,.012)
box('InstrumentBed',(0,.914,-1.25),(1.944,.016,1.332),PEARL,.006)
box('FrontLine',(0,.868,-.565),(1.946,.012,.008),T,.003)
box('RearWall',(0,1.503,-1.93),(1.893,1.182,.045),PEARL,.014)
box('CoolingGrid',(-.689,1.538,-1.904),(.429,.21,.018),C,.006)
for j in range(18):box('Louvers',(-.87+j*.021,1.54,-1.892),(.013,.164,.007),G,.003,seg=2)
box('LEDbar',(0,2.022,-1.89),(1.904,.108,.074),WHITE,.016)
box('Lamp',(0,1.962,-1.872),(1.75,.019,.058),LIGHT,.005)
box('Plate',(0,2.026,-1.85),(.656,.069,.011),P,.004)
box('Plate',(-.691,.817,-.561),(.417,.063,.018),P,.004)
box('Plate',(.69,.817,-.561),(.406,.063,.018),P,.004)
for j in range(3):
    cyl('Status',(.523+j*.024,.817,-.549),.007,.015,LED if j==0 else C,'z',16)
# Warning label, stylised trefoil, fixed safety circuit.
box('Warning',(.7,.496,-.571),(.283,.124,.012),MT,.005)
p=(.615,.495,-.563)
tri('Warning',[(p[0],p[1]+.049,p[2]),(p[0]-.051,p[1]-.041,p[2]),(p[0]+.051,p[1]-.041,p[2])],AMBER)
cyl('Warning',(.615,.484,-.561),.005,.002,BLACK,'z',18,0)
for j in range(3):
    a=TAU*j/3-pi/2
    for k in range(6):
        u=a+(k-3)*.163;v=u+.164
        tri('Warning',[(.615,.484,-.559),(.615+.026*cos(u),.484+.026*sin(u),-.559),(.615+.026*cos(v),.484+.026*sin(v),-.559)],BLACK)
box('BackService',(0,.493,-1.93),(1.74,.547,.062),S,.012)
for j in range(3):
    x=-.54+j*.54
    box('HeatSink',(x,.47,-1.972),(.414,.397,.027),G,.008)
    for n in range(16):box('BackVents',(x,.329+n*.019,-1.99),(.32,.009,.012),C,.002,seg=2)
finish()
# Rigid motor saddle and two protected electrical conduits. These are behind the bearing.
start('MotorSupport')
box('Bed',(0,.954,-1.53),(.86,.063,.52),G,.014)
box('Upright',(0,1.282,-1.458),(.483,.626,.176),S,.027,seg=5)
box('Upright',(0,1.279,-1.377),(.436,.561,.031),G,.018)
cyl('Stator',(0,1.345,-1.331),.227,.091,G,'z',96,.009)
ring('Shoulder',(0,1.345,-1.296),.268,.205,.022,CH,'z',96)
for side in [-1,1]:
    box('Cheek',(side*.257,1.155,-1.471),(.037,.372,.218),P,.009)
    for y in [1.014,1.154,1.293]:
        screw('MountingBolt',(side*.257,y,-1.358),'z',.009)
    cable('Conduit',[(side*.195,1.381,-1.49),(side*.36,1.372,-1.56),(side*.402,1.315,-1.67),(side*.411,1.126,-1.735),(side*.385,1.045,-1.895)],.013,G)
box('RearMark',(0,1.814,-1.887),(.519,.013,.009),T,.002)
finish()
start('Hood')
box('Cap',(0,2.095,-1.263),(2.042,.09,1.439),WHITE,.023,seg=5)
box('ShadowLine',(0,2.047,-.597),(1.953,.03,.075),G,.005)
box('ControlStrip',(0,2.074,-.565),(1.948,.087,.054),WHITE,.012)
box('StatusPad',(.643,2.074,-.532),(.418,.05,.009),G,.003)
box('LowerSeal',(0,.954,-.621),(1.944,.066,.062),PEARL,.008)
for sign in [-1,1]:
    box('FixedPane',(.571*sign,1.506,-.612),(.647,1.052,.009),'Glass',.004)
    box('Safety',(.907*sign,1.508,-.609),(.069,1.075,.068),WHITE,.013)
    box('WindowSeal',(.871*sign,1.505,-.612),(.012,1.054,.031),BLACK,.004)
    box('SideWindow',(.989*sign,1.507,-1.236),(.016,1.106,1.232),'Glass',.004)
    box('RearPanel',(.987*sign,1.509,-1.715),(.054,1.117,.363),WHITE,.012)
    for j in range(4):
        box('Hinge',(.961*sign,1.063+j*.286,-.574),(.056,.101,.017),S,.005)
        screw('HingeFix',(.961*sign,1.063+j*.286,-.565))
    for y in [1.012,1.96]:box('GlassMark',(.733*sign,y,-.606),(.163,.003,.002),'Frost')
# The mobile pane slides on a track forward of the fixed panes, never through them.
box('LowerApron',(0,1.121,-.616),(.505,.292,.016),PEARL,.004)
for h in [1.263,2.014]:
    box('SlideRail',(.258,h,-.582),(1.123,.022,.022),S,.004)
    box('Seal',(.258,h,-.571),(1.102,.008,.004),G,.002)
    for x in [-.29,.802]:box('Stop',(x,h,-.557),(.019,.04,.06),BLACK,.004)
# Fixed beacon sockets. Lenses are independent runtime emissive parts.
cyl('BeaconBase',(-.724,2.151,-.758),.066,.026,P,n=48)
for h in [2.175,2.23,2.286]:
    cyl('LampDivider',(-.724,h,-.758),.049,.011,G,n=40)
cyl('Cap',(-.724,2.296,-.758),.044,.011,S,n=40)
finish()
start('LoadRack')
box('Base',(-.701,1.008,-.498),(.474,.044,.204),PEARL,.012)
box('Band',(-.701,.986,-.391),(.461,.054,.012),P,.005)
for i in range(3):
    x=-.551-.150*i
    box('Slot',(x,1.034,-.462),(.141,.012,.105),G,.005)
    for sign in [-1,1]:
        box('Locator',(x+.067*sign,1.053,-.455),(.006,.036,.079),S,.0015)
        box('Pad',(x+.044*sign,1.040,-.46),(.021,.007,.062),T,.002)
for x in [-.914,-.481]:
    box('Support',(x,.955,-.537),(.021,.092,.107),C,.006)
    box('Support',(x,.925,-.624),(.039,.016,.153),G,.004)
# Raised transfer tray nearer than the specimen rack for one-handed use.
box('TrayPost',(-.515,1.141,-.545),(.028,.25,.036),G,.006)
box('Tray',(-.548,1.259,-.461),(.185,.027,.158),CH,.006)
box('TrayInlay',(-.548,1.273,-.45),(.167,.013,.124),P,.005)
box('TrayBadge',(-.548,1.238,-.376),(.19,.053,.009),P,.004)
for sign in [-1,1]:box('Lip',(-.548+.086*sign,1.278,-.456),(.01,.029,.138),T,.002)
# Instrument power panel above the plinth. Power switches are on a separate keyed socket.
box('Pod',(.055,1.049,-.492),(.233,.245,.118),G,.017,seg=4)
box('Face',(.055,1.049,-.428),(.226,.234,.018),WHITE,.009)
box('Display',(.055,1.136,-.418),(.218,.06,.006),DARK,.003)
for x in [-.002,.112]:
    cyl('Shroud',(x,1.047,-.411),.045,.016,G,'z',48)
    ring('Trim',(x,1.047,-.4),.044,.036,.012,CH,'z',48)
    box('Tag',(x,.975,-.416),(.105,.034,.009),P,.003)
finish()
for m,name,x in [('Red','OnKey',-.002),('Ready','OffKey',.112)]:
    start(name,(x,1.047,-.397))
    cyl('Key',(0,0,.001),.035,.022,m,'z',52,.004)
    ring('Lip',(0,0,.0104),.032,.029,.003,m,'z',52)
    if name=='OnKey':box('Stroke',(0,0,.0125),(.005,.028,.002),LIGHT,.0009)
    else:ring('Stroke',(0,0,.0125),.014,.010,.002,P,'z',36)
    finish()
start('TransferCar',(0,1.345,-.675))
box('Horseshoe',(0,-.081,-.017),(.153,.019,.094),P,.005)
for sign in [-1,1]:
    box('Guide',(.073*sign,-.055,-.014),(.012,.046,.083),S,.002)
    box('Accent',(.073*sign,-.034,-.014),(.012,.006,.083),AMBER,.002)
    box('Grip',(.058*sign,-.0715,-.01),(.022,.006,.066),G,.002)
finish()
start('LoadSlide')
for sign in [-1,1]:
    x=sign*.043
    box('Guide',(x,1.215,-.791),(.025,.026,.253),G,.005)
    cyl('Rod',(x,1.236,-.79),.009,.255,S,'z',28)
    box('Post',(x,1.096,-.798),(.026,.235,.034),PEARL,.005)
    box('Foot',(x,.933,-.798),(.049,.017,.126),G,.004)
finish()
start('DeskStation',(4.37,0,-1.33))
box('Plinth',(0,.095,0),(.77,.168,2.10),G,.02)
box('Case',(0,.547,0),(.85,.895,2.21),WHITE,.024)
box('Deck',(0,.986,0),(.879,.064,2.268),S,.019)
for i in range(3):
    z=-.719+i*.721
    box('ServiceDoor',(-.428,.532,z),(.032,.773,.691),MT,.012)
    box('Slot',(-.452,.795,z),(.024,.037,.348),C,.008)
    for j in range(8):box('Vents',(-.449,.255+j*.021,z),(.01,.009,.48),G,.002)
for i in range(2):
    z=-.519+i*1.022
    box('Tray',(0,1.064,z),(.75,.086,.879),G,.016)
    box('Pump',(0,1.327,z),(.651,.481,.753),WHITE,.024)
    box('Face',(-.331,1.35,z),(.025,.296,.67),P,.009)
    box('LCD',(-.349,1.378,z+.084),(.013,.16,.344),'Screen',.004)
    for j in range(5):box('LCD',(-.357,1.422-j*.023,z+.084),(.005,.009,.21-.021*j),LED)
    cyl('Valve',(-.363,1.316,z-.204),.058,.059,S,'x',36,.006)
    cable('Braid',[(.21,1.57,z+.14),(.24,1.72,z+.13),(.21,1.83,z-.03),(.21,1.81,z-.22),(.18,1.58,z-.194)],.011,G)
finish()

# The room, counters and exterior are separate editable scenes. Desk coordinates are local.
start('Room')
box('Ceiling',(0,3.629,-.1),(10.1,.05,8.08),C)
for x in range(-4,4):
    for j in range(-4,4):
        box('Tiles',(x*1.25+.625,3.601,j+.40),(1.238,.017,.989),WALL,.003,seg=1)
for x in [-3.,0.,3.]:
    for z in [-2.83,-.35,2.1]:
        box('Recess',(x,3.577,z),(1.845,.037,.408),S,.011)
        box('Luminaire',(x,3.554,z),(1.784,.015,.367),LIGHT,.006)
        for j in [-1,0,1]:box('Louvre',(x+.457*j,3.545,z),(.003,.004,.365),MT)
for x in [-4.1,4.1]:
    for z in [-1.25,1.25]:
        box('AirSupply',(x,3.576,z),(.826,.038,.364),PEARL,.012)
        for i in range(13):box('VentSlat',(x,3.553,z-.144+i*.024),(.755,.019,.011),G,.002,seg=1)
for a in [-1,1]:
    box('Bulkhead',(5.04*a,1.80,-.1),(.08,3.6,8.04),MT)
    box('Baseboard',(4.97*a,.085,-.1),(.054,.17,8.),S,.006)
    box('Rail',(4.982*a,2.87,-.1),(.037,.035,8.),PEARL,.003)
    for j in range(8):box('WallPanels',(4.996*a,1.491,-3.6+j),(.012,2.721,.992),WALL,.004,seg=1)
box('Rear',(0,1.8,3.94),(10.1,3.6,.08),WALL)
box('RearSeal',(0,.083,3.879),(10.,.166,.046),S)
for j in range(-4,5):box('RearSeam',(j,1.88,3.898),(.008,3.43,.007),PEARL)
box('Board',(0,1.81,3.85),(3.46,.70,.064),S,.024)
box('Board',(0,1.81,3.815),(3.421,.661,.022),WHITE,.009)
box('RearConsole',(0,1.064,3.818),(2.47,.077,.11),C,.01)
# Two floor ducts and low contrast lane markings.
for s in [-1,1]:
    for z in [-2.375,.412]:
        box('FloorTrim',(1.304*s,.001,z),(.008,.001,.312),T)
        box('FloorTrim',(1.151*s,.001,z+(-.154 if z<0 else .154)),(.308,.001,.008),T)
for z in [1.03,2.96]:
    box('Channel',(3.386,.002,z),(.136,.003,1.51),PEARL)
    for j in range(35):box('Grate',(3.386,.004,z-.68+j*.04),(.104,.002,.009),C)
finish()

start('Windows',(0,0,-4.1))
box('Wall',(0,.507,0),(10.,1.014,.099),WALL)
box('Wall',(0,3.333,0),(10.,.542,.099),WALL)
box('Sill',(0,1.018,.026),(10.,.044,.238),PEARL,.007)
for x in [-4.84,-1.30,1.30,4.84]:box('WallPier',(x,2.04,0),(.314,2.074,.14),WALL,.011)
box('CentrePier',(0,2.039,0),(2.607,2.068,.109),WALL)
box('Board',(0,2.081,.061),(1.997,.736,.032),S,.012)
box('Board',(0,2.081,.083),(1.971,.722,.018),WHITE,.007)
box('BoardLine',(-.939,2.081,.096),(.043,.676,.015),T,.002)
for x in [-3.08,3.08]:
    box('Glass',(x,2.05,-.045),(3.245,1.991,.009),'Glass')
    for r in [-1,0,1]:
        box('Mullion',(x+r*1.615,2.044,.0),(.044,2.05,.119),S,.006)
        box('Seal',(x+r*1.615,2.044,.063),(.012,2.046,.008),C,.002)
    for y in [1.061,2.57,3.045]:box('Mullion',(x,y,.006),(3.264,.05,.117),PEARL,.004)
    box('Rail',(x,3.031,.087),(3.29,.133,.131),WHITE,.013)
    for j in range(13):box('Blind',(x,2.948-j*.032,.085),(3.26,.009,.058),MT,.002,('x',.18),1)
    for a in [-1,1]:
        box('Pull',(x+a*1.43,2.54,.13),(.007,.981,.01),C)
        cyl('Weight',(x+a*1.43,2.039,.13),.011,.063,G,n=12)
    box('CableTray',(x,.973,.099),(3.26,.114,.086),C,.008)
    for j in range(5):
        box('Sockets',(x-1.26+j*.631,.978,.149),(.172,.076,.017),WHITE,.004)
        for a in [-1,1]:cyl('Socket',(x-1.26+j*.631+a*.041,.979,.158),.022,.006,G,'z',12)
finish()

material('Canopy','659578',.02,.75)
material('CanopySun','9bb986',.01,.78)
material('Curtain','bedde3',.25,.22)
material('Anodised','53677a',.64,.32)
start('Courtyard',(0,0,-4.1))
# Distant faculty buildings, service cores, louvers and projecting window sills.
for k in range(10):
    x=-36+7.5*k
    height=8+4*math.sin(k*2.61)+1.2*(k%3)
    z=-23-(k%3)*2
    box('Skyline',(x,height*.5-2,z),(6.82,height,5.3),'Exterior')
    box('Penthouse',(x+.82,height-1.45,z),(2.71,1.1,2.1),C)
    for floor in range(4):
        y=height-3.2-2.3*floor
        if y<-1.5:continue
        box('Fenestration',(x,y,z+2.66),(6.45,1.14,.085),'Curtain')
        box('Reveal',(x,y-.6,z+2.72),(6.95,.12,.32),WALL)
        for col_i in range(7):
            box('Mullion',(x-2.91+col_i*.97,y,z+2.76),(.072,1.27,.19),MT)
for i in range(16):
    x=-15+i*1.95
    z=-5.59+.36*cos(15*i)
    for j in range(7):
        phi=j*2.39996
        y=.12+.6*sin(i*3.86)+.08*j
        shift=(.71-.055*j)*cos(phi)
        end=(x+shift,y,z+.42*sin(phi))
        cable('Bough',[(x,-1.3,z),(x+.31*shift,-.46,z),end],.025,O,n=6)
        profile('Foliage',end,[(.11,-.43),(.39,-.21),(.46,.08),(.32,.30),(.10,.43)],
              'LeavesDark' if j<2 else 'Canopy' if j<5 else 'CanopySun','y',8)

box('Sky',(0,4,-33),(100,48,.2),'Sky')
box('Terrace',(0,-3.12,-13),(70,.28,31),PEARL)
for j in range(5):
    x=-21+j*10.2;z=-11-(j%3)*3.2
    box('Annex',(x,1.16,z),(9.5,9.4,2.3),'Exterior')
    box('Roof',(x,5.94,z),(9.81,.207,2.71),WALL)
    for ix in [-3.96,3.96]:
        box('Stairwell',(x+ix,1.8,z+1.31),(.32,8.1,.32),WALL)
    for k in range(5):
        box('RoofVent',(x-3.+.48*k,6.17,z),(.426,.31,.492),C)
    for level in range(-1,3):
        y=level*2.18+.062
        box('Balcony',(x,y-.681,z+1.26),(9.74,.201,1.035),MT)
        box('CurtainWall',(x,y+.129,z+1.22),(9.354,1.402,.11),'Windows')
        for k in range(-4,5):
            box('Sunshade',(x+k*1.106,y+.131,z+1.447),(.092,1.444,.498),PEARL)
            if (j+k+level)%4==0:box('Interior',(x+k*1.106+.54,y+.28,z+1.286),(.996,.931,.022),'Frost')
        box('Parapet',(x,y+.938,z+1.41),(9.68,.114,.35),WHITE)
for i in range(34):
    x=-16+i*.95; z=-6.4-1.37*sin(i*.745)
    cyl('Tree',(x,-1.39,z),.052,3.61,O,n=7,b=0)
    for j in range(3):
        a=.57+j*.072+.17*cos(i*4.9)
        cyl('Foliage',(x+.31*sin(13*i+j),-.50+.28*j+.39*sin(i*2.2),z),a,.83,'LeavesDark' if j<2 else 'Leaves',n=7,b=.31)
finish()
for name,x,screen in [('Analysis',2.20,True),('Preparation',-1.90,False)]:
    start(name,(x,0,-3.55))
    box('Toe',(0,.069,0),(3.76,.138,.568),G,.013)
    box('Frame',(0,.47,0),(3.916,.736,.634),C,.014)
    box('Worktop',(0,.866,0),(4.,.068,.742),G,.008)
    box('Worktop',(0,.89,0),(4.007,.023,.744),C,.006)
    box('Line',(0,.825,.325),(3.89,.014,.021),T,.002)
    for i in range(6):
        u=(i-2.5)*.646
        for y,h in [(.391,.51),(.746,.165)]:
            box('Drawer',(u,y,.326),(.637,h,.039),WHITE,.008)
            box('Pull',(u,y+h/2-.043,.358),(.241,.018,.027),S,.005)
            for v in [-1,1]:box('Pull',(u+v*.105,y+h/2-.043,.346),(.016,.017,.023),G,.003)
        box('ID',(u-.223,.748,.348),(.088,.032,.008),MT,.003)
    for u in [-1.5,-.80]:
        box('Tray',(u,.936,.071),(.436,.06,.327),PEARL,.016)
        box('Foam',(u,.967,.071),(.419,.019,.304),P,.005)
        for j in range(4):
            for k in range(3):
                a=u-.15+.099*j;z=-.024+.098*k
                cyl('Vial',(a,1.014,z),.031,.078,'Frost',n=20)
                cyl('Cap',(a,1.059,z),.032,.016,[T,GOLD,C][k],n=20)
                cyl('Label',(a,1.012,z),.0315,.026,WHITE,n=16,b=0)
    box('Book',(.493,.918,.14),(.224,.028,.279),T,.006,('y',-.17))
    box('Pages',(.493,.934,.135),(.211,.012,.265),WHITE,.002,('y',-.17))
    for i in range(9):box('Notes',(.497,.941,.061+i*.018),(.128,.001,.002),MT,0,('y',-.17))
    cyl('Pen',(.427,.949,.115),.006,.162,P,'z',12)
    if screen:
        box('Computer',(-.097,1.277,-.046),(.665,.401,.037),BLACK,.015)
        box('LCD',(-.097,1.28,-.024),(.633,.359,.012),'Screen',.004)
        # Godot adds a live texture to the screen. No static ideal curve is embedded.
        cyl('Power',(.179,1.096,-.02),.003,.006,LED,'z',12)
        box('Foot',(-.097,1.083,-.066),(.085,.348,.049),S,.007)
        box('Foot',(-.097,.919,-.06),(.27,.027,.138),G,.006)
        box('Keyboard',(-.097,.917,.189),(.442,.029,.157),BLACK,.007)
        for j in range(5):
            for i in range(16):box('Key',(-.292+i*.026,.934,.136+.027*j),(.021,.006,.021),C)
        box('Mouse',(.202,.928,.175),(.079,.046,.117),G,.018)
        cable('Cord',[(.202,.922,.124),(.23,.916,-.063),(.128,.925,-.24),(-.068,.999,-.24),(-.115,1.247,-.068)],.004,BLACK)
    else:
        box('Centrifuge',(0,1.067,0),(.578,.323,.472),WHITE,.036)
        box('Rim',(0,1.234,0),(.58,.048,.471),G,.013)
        box('Cover',(0,1.271,0),(.575,.044,.465),PEARL,.019)
        cyl('Lid',(0,1.294,0),.153,.008,'Windows')
        box('Control',(0,1.075,.239),(.382,.148,.016),G,.006)
        box('LCD',(-.052,1.075,.251),(.163,.074,.008),T,.003)
        cyl('Encoder',(.12,1.075,.267),.034,.048,S,'z')
    for u in [1.105,1.54]:
        box('Supply',(u,1.174,0),(.393,.54,.46),WHITE,.024)
        box('Backplane',(u,1.184,.231),(.361,.492,.015),PEARL,.006)
        box('Control',(u,1.317,.247),(.326,.119,.023),G,.008)
        box('Display',(u-.057,1.316,.26),(.128,.064,.014),P,.004)
        for j in range(3):cyl('Lamp',(u+.055+.031*j,1.317,.264),.008,.01,LED if j==0 else C,'z',14)
        for j in range(12):box('Fins',(u,1.005+.018*j,.241),(.24,.008,.01),C,.002,seg=1)
    finish()

start('Archive',(-4.6,0,.4))
for n in range(4):
    x=(n-1.5)*.96
    box('Frame',(x,1.155,0),(.95,2.31,.681),PEARL,.014)
    for y,h in [(.551,.989),(1.668,1.194)]:
        box('Door',(x,y,.352),(.932,h,.04),WHITE,.009)
        box('Pull',(x-.36,.971 if y<1 else 1.175,.388),(.146,.018,.03),S,.004)
    box('Glass',(x,1.736,.377),(.817,.849,.016),'Windows',.005)
    for j in range(3):
        box('Shelf',(x,1.427+j*.292,.389),(.808,.015,.015),S)
        for k in range(6):
            if (j+n+k)%4==0:continue
            box('Samples',(x-.326+k*.128,1.479+j*.292,.39),(.091,.082,.012),MT,.003)
            box('Labels',(x-.326+k*.128,1.489+j*.292,.398),(.073,.012,.005),P)
    box('Plate',(x,1.282,.374),(.219,.049,.008),T,.002)
finish()
start('Exit',(4.9,0,1.79))
box('Frame',(0,1.18,0),(1.42,2.36,.14),C,.014)
box('Leaf',(0,1.155,.081),(1.314,2.309,.028),WHITE,.011)
box('GlassFrame',(0,1.601,.098),(.908,.622,.017),G,.006)
box('Glass',(0,1.601,.109),(.86,.57,.011),'Windows',.005)
box('Handle',(-.469,1.072,.16),(.227,.035,.092),S,.009)
box('DoorSign',(0,2.562,.077),(.68,.172,.039),T,.006)
box('Kick',(0,.164,.106),(1.308,.283,.024),PEARL,.003)
finish()
start('PanelMount')
box('Housing',(0,0,-.019),(.434,.594,.034),G,.014,seg=4)
box('Back',(0,0,-.039),(.383,.54,.014),C,.007)
box('Bottom',(0,-.302,-.023),(.422,.022,.034),S,.005)
box('Light',(.159,-.302,-.003),(.063,.004,.004),LED,.001)
box('Clamp',(0,-.181,-.064),(.135,.135,.047),S,.01)
cyl('Arm',(0,-.348,-.074),.023,.339,C)
box('Stand',(0,-.525,-.074),(.33,.024,.214),G,.009)
for i in range(16):box('Vents',(-.128+.017*i,.19,-.048),(.008,.086,.005),G,.001)
finish()

# Independent handheld elements at their grip or hinge origins.
start('SampleCassette',(-.551,1.111,-.462))
# The physical crystal surface passes through the object origin. Y=0 is the diffracting plane.
box('Body',(0,-.046,.011),(.121,.044,.054),G,.005,seg=4)
box('Shoulder',(0,-.024,.011),(.127,.008,.06),WHITE,.002)
box('Badge',(0,-.046,.039),(.106,.033,.003),DARK,.001)
for side in [-1,1]:
    for j in range(6):box('Grip',(.060*side,-.047,-.01+.008*j),(.004,.024,.004),BLACK,.001)
    for z in [-.01,.032]:
        screw('Pin',(.055*side,-.019,z),'y',.003)
box('CleavedCrystal',(0,-.009,.010),(.099,.018,.048),'Crystal',.003,seg=4)
for j in range(4):box('InternalPlanes',(0,-.001-.004*j,.010),(.094,.00074,.046),'Tint')
for side in [-1,1]:box('PrismEdge',(0,-.001,.010+side*.024),(.096,.0017,.001),T,.0004)
finish()
start('Guard',(0,1.511,-.551))
box('SlideGlass',(0,.131,0),(.525,.747,.012),'Glass',.005)
for side in [-1,1]:
    box('Seal',(.257*side,.131,.002),(.009,.732,.017),P,.003)
    box('Trim',(.254*side,.131,.014),(.017,.729,.009),CH,.002)
    box('Runner',(0,.131+.358*side,.001),(.492,.033,.036),S,.006)
    box('Insert',(0,.131+.357*side,.019),(.51,.008,.006),G,.002)
    for x in [-.214,.214]:screw('RunnerBolt',(x,.131+.357*side,.022),'z',.006)
    box('Mount',(-.205,.085*side,.034),(.057,.034,.062),G,.006)
    box('Elbow',(-.205,.085*side,.071),(.038,.031,.035),CH,.006)
    screw('Fixing',(-.205,.085*side,.091),'z',.007)
cyl('Handle',(-.205,0,.073),.0165,.165,BLACK,'y',40,.003)
for k in range(6):
    ring('GripBand',(-.205,(k-2.5)*.021,.073),.017,.015,.009,G,'y',32)
for side in [-1,1]:cyl('Locator',(-.205,side*.068,.073),.0178,.009,AMBER,'y',32)
finish()
# PICO 4 Ultra, no tracking hoop. Godot -Z points away, +Y is the face normal.
# Layout derived from the right-hand photo and PICO 4 Ultra guide p. 8.
material('HomeViolet','7657AE',.08,.34)
material('ButtonBlack','191B23',.06,.44)
material('GripPearl','DDE1E5',.05,.49)
def loft(part,sections,mat,n=44):
    vs=[];faces=[]
    for y,z,rx,rz in sections:
        for i in range(n):
            a=TAU*i/n
            vs.append((rx*cos(a),y,z-rz*sin(a)))
    for j in range(len(sections)-1):
        for i in range(n):
            k=(i+1)%n
            faces.append((j*n+i,j*n+k,(j+1)*n+k,(j+1)*n+i))
    faces.extend([tuple(range(n-1,-1,-1)),tuple(range(len(vs)-n,len(vs)))])
    push(part,mat,vs,faces,range(len(faces)-2))
def glyph(key,x,z):
    paths={'A':[[(-2.25,2.6),(0,-2.6),(2.25,2.6)],[(-1.5,1),(1.5,1)]],
           'B':[[(-1.6,2.6),(-1.6,-2.6),(0.6,-2.6),(1.6,-2.05),(1.6,-.8),(.7,-.1),(-1.6,-.1)],[(.7,-.1),(1.9,.5),(1.9,1.9),(.7,2.6),(-1.6,2.6)]],
           'X':[[(-1.9,-2.55),(1.9,2.55)],[(1.9,-2.55),(-1.9,2.55)]],
           'Y':[[(-2,-2.5),(0,.1),(2,-2.5)],[(0,.1),(0,2.6)]]}
    for path in paths[key]:
        for (a,b),(c,d) in zip(path,path[1:]):
            box('Letter'+key,(x+(a+c)*.0005,.03952,z+(b+d)*.0005),(math.hypot(c-a,d-b)*.001+.00046,.00021,.00069),WHITE,.00007,('y',-math.atan2(d-b,c-a)),2)
for side,hand,keys in [(1,'R','AB'),(-1,'L','XY')]:
    org=Vector((.19*side,1.17,.09))
    start('Ultra'+hand,tuple(org))
    loft('Handle',[(-.047,.055,.007,.009),(-.045,.054,.012,.016),(-.041,.052,.016,.022),(-.035,.048,.017,.025),(-.021,.029,.0177,.030),(-.008,.007,.018,.032),(.003,-.010,.018,.033),(.014,-.020,.019,.035),(.023,-.022,.021,.032)],WHITE)
    loft('UpperShell',[(-.016,-.034,.012,.012),(-.011,-.033,.018,.021),(.001,-.034,.024,.026),(.017,-.034,.030,.029),(.026,-.034,.032,.0315),(.031,-.034,.032,.032),(.033,-.034,.031,.031)],'GripPearl',64)
    ring('Seam',(0,.0323,-.034),.03155,.0304,.00065,PEARL,n=60)
    profile('Face',(0,0,-.034),[(.031,.03255),(.0315,.0332),(.0309,.03434),(.0297,.035),(.026,.03535)],WHITE,n=60)
    for j,letter in enumerate(keys):
        x=side*(-.0002 if j==0 else -.0084); z=-.021 if j==0 else -.03325
        ring('Collar'+letter,(x,.03543,z),.00557,.00489,.00078,C,n=32)
        cyl('Key'+letter,(x,.03718,z),.005,.00448,'ButtonBlack',n=36,b=.00087)
        glyph(letter,x,z)
    for x,z,kind in [(.0156,-.020,'Home'),(.0225,-.0308,'Capture' if side==1 else 'Menu')]:
        x*=side
        ring('Bezel'+kind,(x,.03531,z),.00466,.00413,.00069,C,n=36)
        cyl(kind,(x,.03555,z),.00419,.00116,WHITE,n=30,b=.00035)
        if kind=='Home':ring('HomeIcon',(x,.0362,z),.00223,.00168,.00024,'HomeViolet',n=32)
        elif kind=='Menu':
            for off in [-.0014,0,.0014]: box('MenuIcon',(x,.0362,z+off),(.0043,.00023,.00045),G,.00009)
        else:
            ring('CaptureLens',(x,.0362,z),.001,.00065,.00024,C,n=24)
            for i in [-1,1]:
                for j in [-1,1]:
                    box('CaptureIcon',(x+i*.00145,.0362,z+j*.00205),(.0015,.00025,.0004),C,.00008)
                    box('CaptureIcon',(x+i*.00205,.0362,z+j*.00145),(.0004,.00025,.0015),C,.00008)
    ring('Gimbal',(side*.0099,.0352,-.040),.0067,.0059,.0009,G,n=40)
    cyl('Socket',(side*.0099,.0354,-.040),.0061,.0009,BLACK,n=36)
    # 电池仓沿握柄曲面走线，握持时没有伸出外壳的薄片。
    for edge in [-1,1]:
        pts=[]
        for y,z,rx,rz in [(-.044,.054,.013,.018),(-.041,.052,.016,.022),(-.035,.048,.017,.025),(-.021,.029,.0177,.030),(-.008,.007,.018,.032),(.003,-.010,.018,.033)]:
            pts.append((edge*rx*.87,y,z+rz*.493))
        cable('BatterySeam',pts,.00032,PEARL,8)
    for sign in [-1,1]:cyl('Lanyard',(sign*.003,-.039,.070),.0013,.0014,G,(0,-.54,.84),14)
    finish()
    start('UltraGrip'+hand,tuple(org+Vector((-.017*side,-.002,-.005))))
    box('Grip',(0,0,0),(.008,.016,.019),PEARL,.0038,('x',.56),5)
    finish()
start('UltraStick',(.1999,1.2055,.05))
cyl('Spindle',(0,.004,0),.00365,.008,'ButtonBlack',n=30)
profile('Thumb',(0,0,0),[(.005,.0063),(.007,.0069),(.00755,.0077),(.00755,.0102),(.0067,.011),(.0054,.011),(.0049,.0104)],'ButtonBlack',n=52)
for i in range(42):
    a=i*TAU/42
    box('Knurl',(.00756*cos(a),.009,-.00756*sin(a)),(.00025,.0021,.00032),G,.00009,('y',a),2)
finish()
start('UltraTrigger',(.19,1.185,.030))
box('Index',(0,-.007,-.001),(.023,.022,.012),WHITE,.0057,('x',.28),6)
box('Pad',(0,-.008,-.006),(.020,.016,.003),PEARL,.0014,('x',.28),5)
finish()

# Each exported collection is pivot-local. The native file restores the full assembled layout.
bpy.ops.object.select_all(action='DESELECT')
report={}
for name,(pivot,objs,loc) in packages.items():
    for obj in [pivot]+objs:obj.select_set(True)
    bpy.context.view_layer.objects.active=pivot
    bpy.ops.export_scene.gltf(filepath=str(OUT/(name+'.glb')),export_format='GLB',export_yup=True,use_selection=True,export_cameras=False,export_lights=False,export_animations=False,export_extras=False)
    for obj in [pivot]+objs:obj.select_set(False)
    report[name]={'godotOrigin':loc,'meshes':len(objs),'triangles':sum(sum(len(p.vertices)-2 for p in ob.data.polygons) for ob in objs),'glb_bytes':(OUT/(name+'.glb')).stat().st_size}
    pivot.location=xyz(loc)
    if name in ('SampleStage','Detector'):
        pivot.rotation_euler[1]=math.radians(-18 if name=='SampleStage' else -36)
    if name in ('Archive','Exit','PanelMount'):
        pivot.rotation_euler[2]=math.radians({'Archive':90,'Exit':-90,'PanelMount':math.degrees(-.737)}[name])
    if name=='PanelMount':pivot.location=xyz((.631,1.355,-.694))
# Runtime floor is a shader. Include an editable floor reference in Blender.
bpy.ops.mesh.primitive_cube_add(size=1,location=(0,.10,-.025))
floor=bpy.context.object;floor.name='Floor__Godot_Shader_Reference'
floor.dimensions=(10.,8.,.05);floor.data.materials.append(mats[MT])
bpy.ops.object.select_all(action='DESELECT')
for area in bpy.context.screen.areas if bpy.context.screen else []:
    if area.type=='VIEW_3D':
        area.spaces.active.region_3d.view_distance=4.3
        area.spaces.active.region_3d.view_location=(0,1,1)
        area.spaces.active.shading.color_type='MATERIAL'
        area.spaces.active.overlay.show_floor=False
bpy.ops.wm.save_as_mainfile(filepath=str(ROOT/'晶面之间-科研实验室.blend'),compress=True)
(ROOT/'模型清单.json').write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
print('MODELS',len(report),'TRIANGLES',sum(v['triangles'] for v in report.values()))
