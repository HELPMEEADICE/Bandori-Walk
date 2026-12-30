"""Projection inputs for a Blender camera on square pixels, including off-axis lenses."""
from __future__ import annotations

from math import atan, degrees, isfinite


def camera_optics(lens: dict, width: int, height: int) -> dict:
    """Return Godot KEEP_HEIGHT sizes and offsets as well as a conventional projection matrix.

    Columns from the source camera remain camera-local +X right, +Y up, -Z forward.
    principal_px uses the image top left as (0,0), so pixel centres lie at half integers.
    A perspective lens shift offsets a frustum, never the eye. For parallel projection,
    shift the camera by the equivalent constant displacement along local X and Y.
    """
    if width <= 0 or height <= 0:
        raise ValueError((width,height))
    n, f = map(float,(lens["near"],lens["far"]))
    if not 0. < n < f or not isfinite(f):
        raise ValueError((n,f))
    fit = lens["sensor_fit"]
    if fit not in ("AUTO","HORIZONTAL","VERTICAL"):
        raise ValueError(fit)
    vertical = fit == "VERTICAL" or fit=="AUTO" and height>width
    units = height if vertical else width
    horizontal_px_shift, vertical_px_shift = (k*units for k in lens["shift"])
    cx,cy = .5*width-horizontal_px_shift, .5*height+vertical_px_shift
    # AUTO still uses sensor_width for focal scaling when the output is portrait.
    if lens["kind"] == "PERSP":
        sensor = lens["sensor_height"] if fit=="VERTICAL" else lens["sensor_width"]
        focal_px = units*lens["lens"]/sensor
        fov = degrees(2.*atan(.5*height/focal_px))
        pitch = n/focal_px
        orthographic = False
        mode = "frustum" if any(lens["shift"]) else "perspective"
    elif lens["kind"] == "ORTHO":
        fov = None
        pitch = float(lens["scale"])/units
        orthographic = True
        mode = "orthogonal"
    else:
        raise ValueError("Unsupported camera projection "+lens["kind"])
    if not pitch>0. or not isfinite(pitch):
        raise ValueError(pitch)
    size = height*pitch
    offset = [horizontal_px_shift*pitch,vertical_px_shift*pitch]
    left,right,bottom,top = -cx*pitch,(width-cx)*pitch,(cy-height)*pitch,cy*pitch
    # Blender's clip matrix (OpenGL NDC). Forward+ uses reverse Z for depth samples.
    if orthographic:
        mat = [[2/(right-left),0.,0.,-(left+right)/(right-left)],
               [0.,2/(top-bottom),0.,-(bottom+top)/(top-bottom)],
               [0.,0.,-2/(f-n),-(f+n)/(f-n)], [0.,0.,0.,1.]]
    else:
        mat = [[2*n/(right-left),0.,(left+right)/(right-left),0.],
               [0.,2*n/(top-bottom),(bottom+top)/(top-bottom),0.],
               [0.,0.,-(f+n)/(f-n),-2*f*n/(f-n)],[0.,0.,-1.,0.]]
    return dict(type=mode, fov=fov, near=n, far=f, principal_px=[cx,cy],
                size=size, offset=offset, near_lrtb=[left,right,top,bottom], matrix=mat,
                pixels_per_unit=1./pitch if orthographic else n/pitch)

