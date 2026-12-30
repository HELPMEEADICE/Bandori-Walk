"""Use verified upstream walk waypoints. The game probes floor and full standing clearance
again before listing any bookmark. Interior XY values are not a navigation shortcut."""
from resources import *
def clean(line):
    a=np.asarray(line)[:,:3].astype(float)
    if len(a)<2:return a.tolist()
    b=a[np.r_[True,np.linalg.norm(np.diff(a,axis=0),axis=1)>1.e-4]]
    d=np.diff(b,axis=0)
    d/=np.maximum(1.e-8,np.linalg.norm(d,axis=1,keepdims=True))
    b=b[np.r_[True,np.linalg.norm(np.diff(d,axis=0),axis=1)>1.e-3,True]]
    return np.round(b@C.T,5).tolist()
def work(k):
    places=[];routes={}
    def add(id,area,p,yaw=0,code='',pitch=-4):
        places.append(dict(id=id,name='PLACE_'+area,point=point(xyz(p)),yaw=yaw,pitch=pitch,code=code))
    add('gate','GATE',[0.,{'hanasakigawa':-5.38,'haneoka':-4.86,'tsukinomori':-6.2}[k],-.09 if k=='tsukinomori' else 0.],0,'',{'hanasakigawa':3,'haneoka':6,'tsukinomori':10}[k])
    if k=='hanasakigawa':
        src='reports/083/walk_routes_2.json'
        h=load(root(k)/src)['paths']
        marker={}
        for path in h:
            routes[path['id']]=clean([v for leg in path['legs'] for v in leg['points']])
            for m in path['markers']:marker.setdefault(m['stop'],m['p'])
        for key,area,yaw,code in [('Arrival','ENTRANCE',0,''),('Shoe','LOCKERS',0,''),('M-Hall','CORRIDOR',-90,''),('^M1-585','STAIRS',180,'1F'),('^M2-585','STAIRS',180,'2F'),('^M3-585','STAIRS',180,'3F'),('^M4-585','STAIRS',180,'4F'),('M3-450.Aisle','CLASSROOM',90,'2-A'),('M3-450.Read','CLASSROOM',160,'2-A · 窓'),('M2-360.window','CLASSROOM',-90,'1-B'),('M4-585.RF','ROOF',130,'M'),('Court.Walk','COURT',70,''),('Court.Flowers','GARDEN',90,''),('Court.Arcade','ARCADE',-90,''),('Gym_court','GYM',90,''),('Gym_stage','STAGE',-90,''),('Hall_audience','HALL',180,''),('Field.2','FIELD',0,''),('Kyudo_dojo','ARCHERY',0,''),('Tennis.A','TENNIS',0,''),('Dining_hall','CAFETERIA',0,''),('Club_hall','CLUB',90,''),('Pool_deck','POOL',90,''),('Street.Bank','STREET',0,'')]:
            if key in marker:add(key,area,marker[key],yaw,code.replace('窓','W'))
        for key,area,pos,yaw in [('M2-630','COUNCIL',(9.,25.48,3.6),-142),('M1-000','LIBRARY',(-53.8,25.5,0.),-143),('E2-000','MUSIC',(20.55,12.1,3.6),-65)]:
            add(key,area,pos,yaw,key)
    if k=='haneoka':
        src='reports/tmp/reach_04g_PaletteBase_310.npz'
        with np.load(root(k)/src) as n:
            for code in n.files:routes[code]=clean(n[code][:,[0,1,3]])
            for key,area,yaw in [('@Entrance','ENTRANCE',0),('@Court.Deck','COURT',145),('@Bridge.West','BRIDGE',-90),('W5-A','CLASSROOM',90),('S3-C','CLASSROOM',130),('E2-C','MUSIC',0),('S2-B','COUNCIL',45),('C2-A','ASTRONOMY',90),('Gym_Court','GYM',0),('Gym_Stage','STAGE',180),('Hall_House','HALL',90),('Dining_House','CAFETERIA',0),('Pool_Water','POOL',0),('@Athletic.Field','FIELD',60),('@Tennis.East','TENNIS',90),('@Wild.Garden','GARDEN',0),('@Roof.S','ROOF',180),('@Roof.W','ROOF',-90),('@Roof.E','ROOF',90)]:
                add(key,area,n[key][-1,[0,1,3]],yaw,key[-1] if key.startswith('@Roof') else '' if key.startswith('@') or '_' in key else key)
            stairs=n['W5-A'][:,[0,1,3]]
            for f in range(5):
                z=.36+3.6*f
                ids=np.nonzero(np.abs(stairs[:,2]-z)<.035)[0]
                if len(ids):
                    index=max(0,ids[-1]-5) if f<4 else ids[0]+5
                    if f==4:index=min(index,len(stairs)-1)
                    delta=stairs[min(index+6,len(stairs)-1)]-stairs[index]
                    add('stair%d'%f,'STAIRS',stairs[index],math.degrees(math.atan2(-delta[0],delta[1])),str(f+1)+'F')
        add('lift_s','LIFT',[-15.44,45.80,.36],180,'S · A/B')
        add('lift_w','LIFT',[-15.68,96.6,.36],0,'W · C/D')
    if k=='tsukinomori':
        src='tmp/collision/nav7/to_rooms_usual.json'
        n=load(root(k)/src)
        routes={x:clean(v) for x,v in n.items()}
        for key,area,yaw in [('Forecourt','MAIN',0),('A103','ENTRANCE',90),('A108','CORRIDOR',0),('A202','CLASSROOM',-90),('A302','CLASSROOM',-90),('A101','STAIRS',0),('A201','STAIRS',0),('A301','STAIRS',0),('W102','LIBRARY',90),('W206','COUNCIL',0),('M110','ARCADE',-90),('M201','PRACTICE',145),('M204','MUSIC',90),('H104','HALL',0),('D101','CAFETERIA',0),('G101','GYM',0),('P101','POOL',0),('Field','FIELD',0),('Motto','GARDEN',90),('Gazebo','GAZEBO',-90),('A-RF','ROOF',-90),('M-RF','ROOF',90),('B-RF','ROOF',180),('W-RF','ROOF',-90)]:
            add(key,area,n[key][-1],yaw,key if any(c.isdigit() for c in key) or 'RF' in key else '')
    dump(P/'resources/schools'/(k+'_places.json'),places)
    dump(P/'reports/navigation'/(k+'_paths.json'),dict(source=src,frame='Godot X Y Z metres, foot positions, doors traversable',paths=routes),None)
    print(k,len(places),len(routes))
for k in SCHOOLS:work(k)
