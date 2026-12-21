"""Validate motion, plans and mounted geometry on the offline sandbox only."""
from jaw_lab import setup,LAB,DECK,TEST_APP,PINS,JOB,import_file
import numpy as np
import json,hashlib,math,copy,struct,zipfile,os
from pathlib import Path
ui=setup()
def invoke(op,**params):
    x=ui.send("placement."+op,json.dumps(params))
    assert not x.get('error'),(op,x.get("error"))
    return x
assets=invoke('catalog')['assets']
def item(k,i=1,parent='table',z=0):
    asset=next(a for a in assets if a["key"].startswith(k))
    return dict(id="p"+str(i),on=parent,z=z,x=0,y=0,rz=0,rx=0,ry=0,label=asset['label'],key=asset["key"],normal="+Z",origin=False)
def conf(parts):
    return dict(layers=parts,normal="+Z",dx=0,dy=0,dz=0,datum=[0,0,-21],rotation=0,gauge=True,
        blank=dict(mode='manual',x=1.5,y=-2.5,round=True,w=30,d=30,h=24,support=42,included=True))
def preview(c,**kw):
    return invoke('preview',model='table',config=c,width=590,height=480,seq=62,designing=True,**kw)
def move(c,w,both=True):
    f=preview(c)
    for layer,p in zip(c['layers'],f['layers']):
        m=p['motion']['preset']
        k=(w-m['span'])/2
        m['moves']=[k]*len(m['moves'])
        if not both:
            m['moves'][0]-=5;m['moves'][1]+=5;m['mode']='fixA'
        layer['motion']=m
def parse(raw):
    return np.frombuffer(raw,dtype='3f4,(3,3)f4,u2',offset=84)["f1"].astype('d')
def export(c):
    with zipfile.ZipFile(invoke("export",model="table",config=c)["path"]) as z:
        return parse(z.read("WM100FX_part_01.stl")),json.loads(z.read("WM100FX_assembly.json")),z.read("WM100FX_stock.stl")
deck=LAB/TEST_APP/DECK
def sha(file):return hashlib.sha256(file.read_bytes()).hexdigest()
def restored():
    assert all(sha(deck/k)==v for k,v in PINS['standard']['files'].items())
def save(c):
    row=invoke('savePlan',model="table",config=c,key="",label="离线验证")['saved']
    fresh=next(x for x in invoke('catalog')['plans'] if x['id']==row['id'])
    if fresh['config']!=c:
        print('config comparison',[(x['motion']['moves'],y['motion']['moves']) for x,y in zip(fresh['config']['layers'],c['layers'])])
        for x,y in zip(fresh['config']['layers'],c['layers']):
            assert np.allclose(x['motion']['moves'],y['motion']['moves'],atol=.0000001,rtol=0.)
    assert fresh['signature']==row['signature'],(fresh['signature'],row['signature'])
    return fresh
def mount(row):
    invoke('switch',id=row['id'],signature=row['signature'],confirmed=True)
    status=ui.do('status','step')
    assert status['planKey']==row['id']
    assert all(sha(deck/'collision_model'/p.name)==sha(p) for p in (deck/'CNCSim_fixture').glob("*.stl"))
    return [(deck/'CNCSim_fixture'/file).read_bytes() for file in ['base.stl','calibration_sphere.stl']]+[(deck/'config/Config3D.ini').read_bytes()]
def boxes():
    # Two movable rectangular jaws and a bed with no source assembly tree.
    raw=bytearray(80)+struct.pack('<I',36)
    for lo,hi in [((-35,-25,0),(35,25,8)),((-26,-15,8),(-10,15,22)),((10,-15,8),(26,15,22))]:
        pts=[tuple(hi[k] if i&(1<<k) else lo[k] for k in range(3)) for i in range(8)]
        for a,b,c,d in [(0,2,3,1),(4,5,7,6),(0,1,5,4),(2,6,7,3),(0,4,6,2),(1,3,7,5)]:
            for t in [(a,b,c),(a,c,d)]:
                raw+=struct.pack("<12fH",0,0,0,*pts[t[0]],*pts[t[1]],*pts[t[2]],0)
    file=JOB/"rectangular-multi.stl";file.write_bytes(raw)
    return import_file(ui,file)['file']
try:
    if ui.do()['phase']=='step':ui.do('factory','factory')
    restored()
    box=boxes();assets.append(box)
    b=conf([item(box['key'])])
    preset=preview(b)['layers'][0]['motion']['preset']
    assert preset['angle']==0 and preset['span']==20 and preset['groups']==[-1,0,1]
    move(b,30,False);b["rotation"]=90
    p,meta,_=export(b)
    assert np.allclose(meta["layers"][0]["bodyOffsets"],[[0,0,0],[0,0,0],[0,10,0]],atol=.00003)
    print('PASS generic X-axis rectangular vise and rotated fixed-A motion',flush=True)
    # A stamp mismatch must never apply the offsets to different bodies.
    bad=copy.deepcopy(b);bad['layers'][0]['motion']['tag']='wrong'
    assert 'error' in ui.send('placement.preview',json.dumps(dict(model='table',config=bad)))
    base=conf([item('c8cb44')]);base['layers'][0]['rz']=37
    f0=preview(base);p0,_,stock0=export(base)
    move(base,30)
    f1=preview(base);p1,record,stock1=export(base)
    assert f0["delta"]==f1["delta"] and f0["t"]==f1["t"] and stock0==stock1
    assert not f1['collision'] and f1['closed'] and len(f1['layers'][0]['guide'])==73
    assert np.array_equal(p0[3364:],p1[3364:])
    for lo,hi,a in [(0,1116,180),(1116,2282,60),(2282,3364,-60)]:
        d=np.radians(a+37)
        assert np.allclose(p1[lo:hi]-p0[lo:hi],14.9*np.array([np.cos(d),np.sin(d),0]),atol=.00007)
    r1=save(base);visible1,gauge1,ini1=mount(r1)
    move(base,40);r2=save(base);visible2,gauge2,ini2=mount(r2)
    assert r1["signature"]!=r2["signature"] and r1["g54"]==r2["g54"]
    assert visible1!=visible2 and gauge1==gauge2 and ini1==ini2
    diff=parse(visible2)-parse(visible1)
    assert (np.linalg.norm(diff[:,0],axis=1)>.001).sum()==3364
    assert np.allclose(np.linalg.norm(diff[-124438:-121074],axis=2),5,atol=.0001)
    print('PASS SZ03 saved, reopened, mounted 30->40, all moving triangles delta 5 mm, identical display/collision, G54 and gauge unchanged',flush=True)
    pair=conf([item('3d0bb'),item('bac93',2,"p1",-10)])
    pair['blank'].update(round=False,w=24,d=24)
    move(pair,24);v1,h1,c1=mount(save(pair))
    move(pair,34,False);v2,h2,c2=mount(save(pair))
    assert v1!=v2 and h1==h2 and c1==c2
    dp=parse(v2)-parse(v1)
    assert np.max(abs(dp[:,:,1:]))<.0001
    assert np.all(np.isclose(dp[:,:,0],0,atol=.0001)|np.isclose(dp[:,:,0],10,atol=.0001))
    count=(dp[:,0,0]>5).sum()
    # Includes two coplanar contact triangles sewn back onto the moving jaw.
    assert count==15320+24938+2*1460,count
    print('PASS 1015S + inserts, only B slide/jaw/two screws moved 10 mm',flush=True)
    ui.do('factory','factory')
    restored()
    print('PASS all 32 factory files restored',flush=True)
    def pick(c,target=None,model='table',seq=125):
        f=invoke('preview',model=model,config=c,width=760,height=560,seq=seq,pitch=90,zoom=1.65,yaw=0,selectSeat=True,solidStock=c['blank'])
        assert f['selectSeat'] and not f['solidStock']
        levels={}
        for y in range(144,433,8):
            for x in range(216,565,8):
                hit=invoke("pick",model=model,view=seq,stockSeat=True,x=x/760,y=y/560)
                if hit.get('seat'):
                    levels.setdefault(hit['height'],hit['seat'])
                    if hit['height']==target:return hit['seat']
        if target is not None:raise AssertionError((target,list(levels)))
        return levels
    supported=conf([item("c8cb44")])
    supported['seat']=pick(supported,48.729)
    assert 'error' in ui.send('placement.pick',json.dumps(dict(model='table',view=124,stockSeat=True,x=.5,y=.5)))
    supported['blank']['support']=48.729
    move(supported,34)
    assert preview(supported)['seatHeight']==48.729
    plan=save(supported)
    assert plan["config"]["seat"]==supported["seat"]
    mesh,meta,raw=export(plan["config"])
    zlist=parse(raw)[:,:,2]
    assert np.allclose([zlist.min(),zlist.max()],[48.729,72.729],atol=0.00001,rtol=0.)
    assert meta["config"]["seat"]==supported["seat"]
    geometry,gauge,data=mount(plan)
    assert b'ClampAxisZ = -148.361000' in data
    for axis,value in zip("XY",plan["g54"]):
        assert ("G54StockMidPoint%s = %.8f"%(axis,value)).encode() in data
    move(supported,38)
    supported['blank']['h']=31
    plan2=save(supported)
    visual2,gauge2,data2=mount(plan2)
    assert plan["g54"]==plan2["g54"] and data==data2 and gauge==gauge2 and geometry!=visual2
    zlist=parse(export(plan2["config"])[2])[:,:,2]
    assert np.allclose([zlist.min(),zlist.max()],[48.729,79.729],atol=0.00001,rtol=0.)
    print("PASS seat persisted and exported, mounted height, stock height independent of jaw opening and G54 XY",flush=True)
    for bad in ['key','mesh','face','tilt','height']:
        c=copy.deepcopy(supported)
        if bad=='tilt':c['layers'][0]['rx']=30
        elif bad=='height':c['blank']['support']+=1
        elif bad=='face':c['seat']['face']=200000000
        else:c['seat']['owner'][bad]='mismatch'
        f=preview(c)
        assert f["seatError"] or bad=="height"
        for op in ("savePlan","export"):
            assert 'error' in ui.send("placement."+op,json.dumps(dict(model='table',config=c,label="stale",key="")))
    pair=conf([item('3d0bb'),item('bac93',2,"p1",-10)])
    pair['blank'].update(round=False,w=24,d=24)
    pair["seat"]=pick(pair,77.5)
    assert pair["seat"]["owner"]["layer"]=="p2"
    pair["layers"][0]["z"]=2.125
    move(pair,34,False)
    assert preview(pair)["seatHeight"]==79.625
    supported["layers"][0]["z"]=1.125
    supported["dz"]=2.5
    assert preview(supported)['seatHeight']==52.354
    for kit,z in [('small',31.),('case35',56.),('thin',31.)]:
        c=conf([]);c['blank'].update(round=False,support=z)
        c["seat"]=pick(c,z,kit)
        c["blank"]["w"]=32
        assert invoke('preview',model=kit,config=c)['seatHeight']==z
    print("PASS wrong mesh/owner, tilt, stale height, stacked 1015S and official jaws",flush=True)
    ui.do("factory","factory");restored()
    print("PASS after seat mounting all 32 files restored")
finally:
    ui.disable()
    ui.close()
