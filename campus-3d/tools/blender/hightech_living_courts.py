"""Native geometry for the six individually traced fields south of the dorms.

No official image is distributed with the game. The four corners of every
painted rectangle and both surrounding pads come from the orthographic artwork.
"""
import math
from mathutils import Vector
import build_d201 as lib
from build_middle_sports import beam

PALETTE={"court_asphalt":"#506f76","court_blue":"#398ab1","court_clay":"#ad6551",
         "court_teal":"#488477","court_line":"#e9e4d0","basket_rim":"#af6839"}

def build(col,specs,ground,surface,ribbon):
    result=[]
    for spec in specs:
        basketball=spec["kind"]=="basketball"
        outline=[ground(p) for p in spec["points"]]
        pad=lib.Mesh(spec["id"]+"_Independent_Pad",col)
        surface(pad,outline,.06,"court_asphalt" if basketball else "court_clay")
        pad.finish()
        for index,raw in enumerate(spec["painted_quads"],1):
            quad=[ground(p) for p in raw]
            court=lib.Mesh(f"{spec['id']}_{index:02}_Editable_Courts_And_Lines",col)
            at=lambda u,v:quad[0].lerp(quad[1],u).lerp(quad[3].lerp(quad[2],u),v)
            surface(court,quad,.073,"court_blue" if basketball else "court_teal")
            def stripe(points,loop=False):
                ribbon(court,points,.105,.095,"court_line",loop)
            stripe(quad,True)
            stripe([at(0,.5),at(1,.5)])
            if basketball:
                stripe([at(.5+.145*math.cos(i*math.tau/36),.5+.072*math.sin(i*math.tau/36)) for i in range(36)],True)
                for end,inside in ((0,1),(1,-1)):
                    stripe([at(.35,end),at(.35,end+inside*.18),at(.65,end+inside*.18),at(.65,end)])
                    stripe([at(.5+.15*math.cos(i*math.pi/20),end+inside*(.18+.075*math.sin(i*math.pi/20))) for i in range(21)])
                    stripe([at(.5+.43*math.cos(i*math.pi/28),end+inside*(.055+.23*math.sin(i*math.pi/28))) for i in range(29)])
                    p=at(.5,end)
                    direction=(at(.5,.5)-p).normalized()
                    side=Vector((-direction.y,direction.x))
                    post=p-direction*.18
                    court.box((post.x,post.y,1.55),(.13,.13,3.1),"rail")
                    back=p+direction*.45
                    beam(court,(*post,3.07),(*back,3.16),.10,"trim")
                    board=[(*q,z) for q,z in ((back-side*.57,2.94),(back+side*.57,2.94),(back+side*.57,3.65),(back-side*.57,3.65))]
                    court.face(board,"court_line");court.face(list(reversed(board)),"court_line")
                    ring_center=back+direction*.24
                    ring=[ring_center+Vector((math.cos(i*math.tau/16),math.sin(i*math.tau/16)))*.23 for i in range(16)]
                    ribbon(court,ring,.045,3.07,"basket_rim",True)
            else:
                for side in (.12,.88): stripe([at(side,0),at(side,1)])
                for line in (.24,.76): stripe([at(.12,line),at(.88,line)])
                stripe([at(.5,.24),at(.5,.76)])
                left,right=at(-.035,.5),at(1.035,.5)
                beam(court,(*left,1.0),(*right,1.0),.07,"trim")
                for p in (left,right):beam(court,(*p,.08),(*p,1.12),.09,"rail")
                for k in range(1,max(2,round((right-left).length/.22))):
                    p=left.lerp(right,k/max(2,round((right-left).length/.22)))
                    beam(court,(*p,.16),(*p,.98),.026,"rail")
                for h in (.32,.55,.78):
                    beam(court,(*left,h),(*right,h),.026,"rail")
            court.finish()
        result.append({"id":spec["id"],"kind":spec["kind"],"count":len(spec["painted_quads"]),"polygon":[list(p) for p in outline]})
    return result
