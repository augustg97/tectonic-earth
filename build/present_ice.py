"""Write present_ice.json: today's glaciers and ice shelves as outlines (3.38).

    python3 present_ice.py DIR      with DIR holding, from github.com/nvkelso/natural-earth-vector/geojson,
                                    ne_10m_glaciated_areas.geojson and
                                    ne_50m_antarctic_ice_shelves_polys.geojson (public domain)

Every glacier over 8 km2, thinned to about 2 km (6 km south of 60 S). Read by
ice_field.py for the keyframe at 0 Ma; run that with --only 0 afterwards.
"""
import json, math, os, sys
HERE=os.path.dirname(os.path.abspath(__file__)); SRC=sys.argv[1]
d=json.load(open(os.path.join(SRC,'ne_10m_glaciated_areas.geojson')))
sh=json.load(open(os.path.join(SRC,'ne_50m_antarctic_ice_shelves_polys.geojson')))
def area(r):
    a=0
    for (x0,y0),(x1,y1) in zip(r,r[1:]): a+=math.radians(x1-x0)*(2+math.sin(math.radians(y0))+math.sin(math.radians(y1)))
    return abs(a*6371**2/2)
def thin(r,km):
    o=[r[0]]
    for p in r[1:-1]:
        dx=(p[0]-o[-1][0])*math.cos(math.radians(p[1]))*111; dy=(p[1]-o[-1][1])*111
        if dx*dx+dy*dy>km*km:o.append(p)
    o.append(r[-1]); return o
out=[];n=0
for src,small in ((d,8),(sh,0)):
  for f in src['features']:
    g=f['geometry']; ps=[g['coordinates']] if g['type']=='Polygon' else g['coordinates']
    for p in ps:
        if area(p[0])<small: continue
        q=[]
        for i,r in enumerate(p):
            if i and area(r)<25: continue
            south=sum(y for _,y in r)/len(r)<-60
            t=thin(r,6 if south else 2)
            if len(t)>=4: q.append([round(v,2) for xy in t for v in xy])
        if q: out.append(q); n+=sum(len(r) for r in q)
json.dump(out,open(os.path.join(HERE,'present_ice.json'),'w'),separators=(',',':'))
print(len(out),n)
