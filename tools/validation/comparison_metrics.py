"""Independent pairs, full resolution, square pixels. Input RGB is uint8 sRGB.

SSIM is luminance SSIM using Gaussian 11x11 windows, sigma 1.5, K1=.01,
K2=.03 and the population variance. Only centres of valid windows contribute.
PSNR, colour difference, direct RGB difference and luminance use all pixels.
No registration, post-exposure fitting, resizing or denoising is performed.
"""
from __future__ import annotations

import math
import numpy as np
from scipy.ndimage import gaussian_filter, maximum_filter, minimum_filter, sobel, distance_transform_edt

REC709=np.array([.2126,.7152,.0722],np.float32)
XYZ=(np.array([[.4124564,.3575761,.1804375],
              [.2126729,.7151522,.0721750],
              [.0193339,.1191920,.9503041]],np.float32)
     /np.array([[.95047],[1.],[1.08883]],np.float32))
SCALAR=np.arange(256,dtype=np.float32)/255.
LINEAR=np.where(SCALAR<=.04045,SCALAR/12.92,((SCALAR+.055)/1.055)**2.4)


def srgb(rgb):
    a=np.asarray(rgb)
    return np.where(a<=.0031308,a*12.92,1.055*(a**(1./2.4))-.055)


def lab(linear):
    xyz=linear@XYZ.T
    f=np.where(xyz>(6/29)**3,np.cbrt(xyz),xyz*(841/108)+4/29)
    x,y,z=f[:,:,0],f[:,:,1],f[:,:,2]
    return np.stack((116*y-16,500*(x-y),200*(y-z)),axis=-1)


def ssim(a,b):
    if min(a.shape)<11 or a.shape!=b.shape or a.ndim!=2:
        raise ValueError('SSIM inputs must be equal-sized luminance images, at least 11 pixels per side')
    def avg(x):
        return gaussian_filter(x,1.5,mode='reflect',radius=5)[5:-5,5:-5]
    x,y=a.astype(np.float64),b.astype(np.float64)
    m1,m2=avg(x),avg(y)
    va,vb=avg(x*x)-m1*m1,avg(y*y)-m2*m2
    ab=avg(x*y)-m1*m2
    result=((2*m1*m2+.01**2)*(2*ab+.03**2))/((m1*m1+m2*m2+.01**2)*(va+vb+.03**2))
    return float(result.mean())


def psnr(a,b):
    mse=np.mean((a.astype(np.float32)-b.astype(np.float32))**2,dtype=np.float64)
    return None if mse==0 else float(10.*math.log10(255.**2./mse))


def pct(values,percentile):
    return float(np.percentile(values,percentile)) if values.size else None


def average(values):
    return float(np.mean(values,dtype=np.float64)) if values.size else None


def rate(mask,valid=None):
    if valid is None: return average(mask)
    count=np.count_nonzero(valid)
    return float(np.count_nonzero(mask&valid)/count) if count else None


def disagreement(a,b):
    return dict(reference_fraction=rate(a),game_fraction=rate(b),intersection_over_union=rate(a&b,a|b))


def edges(yr):
    # Sobel step response normalised to 1 for the axis-aligned black/white step.
    return np.hypot(sobel(yr,axis=0),sobel(yr,axis=1))>.4


def boundary_scores(a,b,radius=2.):
    if not np.any(a) or not np.any(b):
        return dict(reference_pixels=int(a.sum()),game_pixels=int(b.sum()),precision=None,recall=None,f1=None)
    to_reference=distance_transform_edt(~a)[b]
    to_game=distance_transform_edt(~b)[a]
    recall=rate(to_game<=radius)
    precision=rate(to_reference<=radius)
    return dict(reference_pixels=int(a.sum()),game_pixels=int(b.sum()),radius_px=radius,
                mean_error_px=.5*(average(to_reference)+average(to_game)),
                precision=precision,recall=recall,f1=2*precision*recall/(precision+recall) if precision+recall else 0.)


def depth_metrics(depth,game,vegetation,transparent,building):
    if depth.shape!=game.shape or not np.isfinite(game).all() or np.any(game<0.):
        raise ValueError('Invalid camera depth data')
    ref=depth>0.
    played=game>0.
    valid=ref&played
    residual=np.abs(depth-game)
    relative=residual/np.maximum(depth,.0001)
    def outline(d):
        v=maximum_filter(d,size=3)
        return (v>0.) & ((v-minimum_filter(d,size=3))>np.maximum(.1,.03*v))
    discontinuous=outline(depth)
    edges_game=outline(game)
    structural=maximum_filter(building&~vegetation&~transparent,size=5)
    architectural=~(maximum_filter(vegetation,size=5)|maximum_filter(transparent,size=5))
    clean=architectural&~discontinuous
    def stats(predicate):
        both=predicate&valid
        r=residual[both]
        return dict(pixels=int(np.count_nonzero(both)),median_m=pct(r,50),p95_m=pct(r,95),
                    reference_relative_mean=average(relative[both]),below_1pct=rate(relative<.01,both),
                    within_2cm=rate(residual<=.02,both),over_50cm=rate(residual>.50,both))
    def near_far(field):
        # Check simultaneous foreground/background ordering of horizontal and vertical pairs.
        correct=0
        count=0
        for axis in [0,1]:
            aa,bb=(slice(None,-8),slice(8,None))
            prior=np.swapaxes(field,axis,0)
            second=np.swapaxes(game,axis,0)
            mask=np.swapaxes(valid,axis,0)
            dr=prior[aa]-prior[bb]
            dg=second[aa]-second[bb]
            q=mask[aa]&mask[bb]&(np.abs(dr)>np.maximum(.10,np.maximum(prior[aa],prior[bb])*.03))
            count+=int(np.count_nonzero(q))
            correct+=int(np.count_nonzero(q&(dr*dg>0)))
        return dict(separation_px=8,pairs=count,correct_fraction=correct/count if count else None)
    return dict(foreground=disagreement(ref,played),all_shared=stats(valid),
                opaque_interior=stats(clean),through_transparency=stats(transparent),
                foliage=stats(vegetation),depth_boundaries=boundary_scores(discontinuous,edges_game),
                building_boundaries=boundary_scores(discontinuous&structural,edges_game&structural),
                opaque_boundaries=boundary_scores(discontinuous&architectural,edges_game&architectural),
                ordering=near_far(depth),reference_missing=rate(~played,ref),extra_game_geometry=rate(~ref,played))


def material_ids(reference,materials,palette,game_id):
    if game_id is None: return None
    if game_id.shape != (*reference.shape,3):
        raise ValueError('Godot material pass must match the image dimensions')
    encoded=np.array([[0.,0.,0.]]+[palette[x['name']] for x in materials[1:]],dtype=np.float32)
    expected=np.rint(srgb(encoded)*255).astype(np.int16)
    return (reference!=0)&(np.max(np.abs(game_id.astype(np.int16)-expected[reference]),axis=-1)<=2)


class ColourPair:
    def __init__(self,a,b):
        if a.shape!=b.shape or len(a.shape)!=3 or a.shape[2]!=3 or a.dtype!=np.uint8 or b.dtype!=np.uint8:
            raise ValueError('Matched uint8 RGB arrays required')
        self.a=a
        self.b=b
        self.y1=a.astype(np.float32)@REC709/255.
        self.y2=b.astype(np.float32)@REC709/255.
        first=LINEAR[a]
        second=LINEAR[b]
        self.lum1=first@REC709
        self.lum2=second@REC709
        delta=lab(second)-lab(first)
        self.de=np.sqrt(np.einsum('ijk,ijk->ij',delta,delta))
        self.pixel_abs=np.abs(a.astype(np.int16)-b.astype(np.int16)).astype(np.uint8)

    def block(self,mask):
        if not np.any(mask):return dict(pixels=0)
        return dict(pixels=int(np.count_nonzero(mask)),mean_delta_e76=average(self.de[mask]),
                    reference_luma=average(self.y1[mask]),godot_luma=average(self.y2[mask]),
                    reference_luminance=average(self.lum1[mask]),godot_luminance=average(self.lum2[mask]),
                    mean_rgb_error=average(self.pixel_abs[mask]))

    def summary(self):
        return dict(ssim=ssim(self.y1,self.y2),psnr_db=psnr(self.a,self.b),
                    identical=bool(not np.any(self.pixel_abs)),lpips=None,
                    lpips_note='Unavailable offline. The local environment lacks the LPIPS model and weights.',
                    rgb_mae=average(self.pixel_abs),delta_e76_mean=average(self.de),
                    delta_e76_p50=pct(self.de,50),delta_e76_p95=pct(self.de,95),
                    luma_reference=average(self.y1),luma_godot=average(self.y2),
                    luminance_reference=average(self.lum1),luminance_godot=average(self.lum2),
                    rgb_reference=[average(self.a[:,:,k]) for k in range(3)],
                    rgb_godot=[average(self.b[:,:,k]) for k in range(3)],
                    bright_y90=disagreement(self.y1>=.9,self.y2>=.9),
                    dark_y18=disagreement(self.y1<=.18,self.y2<=.18),
                    luma_edges=boundary_scores(edges(self.y1),edges(self.y2)))

    def by_material(self,reference,materials,matched=None):
        # Keep the all-source count and source colour error even if no ID agrees.
        # This prevents a missing mesh from disappearing in matched-only analysis.
        n=len(materials)
        index=reference.ravel()
        def totals(group,values=None):
            if values is not None:values=values.ravel()
            return np.bincount(group,weights=values,minlength=n)
        pixels=totals(index)
        projection_de=totals(index,self.de)
        group=index if matched is None else np.where(matched.ravel(),index,0)
        counts=totals(group)
        count_safe=np.maximum(counts,1)
        rgb1=(np.array([totals(group,self.a[:,:,j]) for j in range(3)])/count_safe).T
        rgb2=(np.array([totals(group,self.b[:,:,j]) for j in range(3)])/count_safe).T
        de=totals(group,self.de)/count_safe
        out=[]
        for i in np.flatnonzero(pixels[1:])+1:
            name=materials[int(i)]
            row=dict(name=name['name'],shader=name['shader'],source_pixels=int(pixels[i]),
                     projected_delta_e76=float(projection_de[i]/pixels[i]),pixels=int(counts[i]))
            if counts[i]:
                row.update(delta_e76=float(de[i]),reference_rgb=rgb1[i].tolist(),godot_rgb=rgb2[i].tolist())
            out.append(row)
        return sorted(out,key=lambda row:-row['source_pixels'])



def depth_error_map(reference,game):
    """Classification of each non-sky sample with a fixed, shared legend."""
    valid=(reference>0.)&(game>0.)
    delta=np.abs(reference-game)/np.maximum(reference,1.e-5)
    # black sky, teal <1%, amber 1-5%, red >=5%, magenta missing and cyan extra.
    index=np.where(valid,1+(delta>=.01).astype(np.uint8)+(delta>=.05).astype(np.uint8),0)
    index[(reference>0.)&(game==0.)]=4
    index[(reference==0.)&(game>0.)]=5
    palette=np.array([[14,22,35],[39,121,119],[252,180,72],[240,76,63],[238,60,199],[82,208,251]],dtype=np.uint8)
    return palette[index]


def group_map(codes,types,sun):
    """Diagnostic regions used by the material and daylight statistics."""
    index=np.zeros_like(sun)
    index[sun==1]=1
    index[sun==2]=2
    for key,value in [('sky',3),('foliage',4),('glazing',5),('water',6)]:
        if key in codes:
            index[types==codes[key]]=value
    return np.array([[86,91,108],[252,212,132],[143,120,193],[21,35,55],
                     [76,170,105],[100,197,231],[36,91,215]],dtype=np.uint8)[index]
