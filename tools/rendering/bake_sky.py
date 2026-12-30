"""Sunless HDR latlongs. Integrate single scattering in km for eight elevations.
+X is east, relative azimuth zero is forward. Texel centres, RGBA16F, little endian.
No solar disk or terrain is baked. The live sky supplies occlusion and ground bounce.
"""
from pathlib import Path
import numpy as np

W,H=256,96
ELEVATIONS=[-8,-4,0,4,9,20,42,76]
ROOT=Path(__file__).resolve().parents[2]
R=6371.
B_R=np.array([.005802,.013558,.0331])
B_M=.003996
OZONE=np.array([.00065,.00188,.000085])
def distance(r,mu,outer):
    return -(r*mu)+np.sqrt(np.maximum(0,(r*mu)**2+outer**2-r**2))
def column(h):
    return np.stack((np.exp(-h/8.),np.exp(-h/1.2),np.maximum(0,1-np.abs(h-25.)/15)),axis=-1)
def attenuation(thickness):
    return np.exp(-(thickness[...,0:1]*B_R+thickness[...,1:2]*B_M*1.11+thickness[...,2:3]*OZONE))
def frame(el):
    az=((np.arange(W)+.5)/W-.5)*np.pi*2
    mu=np.sin(((np.arange(H)+.5)/H)**2*np.pi/2)[:,None]
    sx,sy=np.cos(np.radians(el)),np.sin(np.radians(el))
    dot=mu*sy+np.sqrt(1-mu*mu)*np.cos(az)*sx
    phase_r=(3./(16*np.pi))*(1+dot**2)
    g=.76
    phase_m=(1-g*g)/(4*np.pi*(1+g*g-2*g*dot)**1.5)
    height=R+.04
    length=distance(height,mu,R+80)
    accum=0
    col=np.zeros((H,1,3))
    for i in range(26):
        t0,t1=(i/26)**2,((i+1)/26)**2
        ds=length*(t1-t0)
        x=length*(t0+t1)*.5
        r=np.sqrt(height**2+x**2+2*height*x*mu)
        atm=column(r-R)*ds[...,None]
        sun=(height*sy+x*dot)/r
        vis=sun>-np.sqrt(1-(R/r)**2)
        end=distance(r,sun,R+80)
        trans=0
        for j in range(10):
            a,b=(j/10)**2,((j+1)/10)**2
            d=end*.5*(a+b)
            h=np.sqrt(r*r+d*d+2*r*d*sun)-R
            trans+=column(np.maximum(h,0))*(end*(b-a))[...,None]
        flux=attenuation(trans+col+atm*.5)*vis[...,None]
        accum+=flux*(B_R*atm[...,0:1]*phase_r[...,None]+B_M*atm[...,1:2]*phase_m[...,None])
        col+=atm
    # Relative energy for the Blender daylight key. Preserve the Mie halo above 1.
    rgb=accum*23.
    return np.concatenate((rgb,np.ones((H,W,1))),axis=-1).astype('<f2')

if __name__=='__main__':
    with (ROOT/'assets/airlight.bw').open('wb') as out:
        for angle in ELEVATIONS:
            hdri=frame(angle)
            assert np.isfinite(hdri).all()
            print(angle,hdri[...,:3].mean((0,1)),hdri[...,:3].max())
            out.write(hdri.tobytes())
