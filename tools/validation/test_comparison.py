"""Offline deterministic tests for the camera and frame-matching tools.

Uses small analytic arrays and synthetic triangles, no project scene and no GPU.
Run using the Python interpreter with numpy, scipy and Pillow. The projector tests
compile the same local Rust source used for the full geometric projections.
"""
import math
import unittest

import numpy as np

from audit_references import ROOT
from comparison_metrics import (LINEAR, ColourPair, boundary_scores, depth_metrics,
                                depth_error_map, group_map, lab, material_ids,
                                psnr, srgb, ssim)
from optics import camera_optics
from source_geometry import ALPHA, C, native, project, world_to_camera


class Photometry(unittest.TestCase):
    def setUp(self):
        self.black = np.zeros((13, 19, 3), np.uint8)
        self.white = np.full_like(self.black, 255)

    def test_identical(self):
        rgb = np.random.default_rng(643).integers(256, size=(29, 31, 3), dtype=np.uint8)
        pair = ColourPair(rgb, rgb)
        row = pair.summary()
        self.assertTrue(row['identical'])
        self.assertEqual(row['ssim'], 1.)
        self.assertIsNone(row['psnr_db'])
        self.assertEqual(row['rgb_mae'], 0.)
        self.assertEqual(row['delta_e76_mean'], 0.)
        self.assertFalse(pair.pixel_abs.any())
        self.assertEqual(pair.block(np.zeros(rgb.shape[:2], bool)), {'pixels': 0})

    def test_black_white_and_subtraction(self):
        pair = ColourPair(self.black, self.white)
        row = pair.summary()
        self.assertFalse(row['identical'])
        self.assertAlmostEqual(row['ssim'], .0001 / 1.0001, places=8)
        self.assertEqual(row['psnr_db'], 0.)
        self.assertEqual(row['rgb_mae'], 255.)
        self.assertAlmostEqual(row['delta_e76_mean'], 100., places=4)
        self.assertTrue((pair.pixel_abs == 255).all())
        self.assertEqual(row['bright_y90']['intersection_over_union'], 0.)
        self.assertEqual(row['dark_y18']['intersection_over_union'], 0.)
        self.assertAlmostEqual(psnr(self.black, self.black+1), 20.*math.log10(255.), places=8)

    def test_lab_primaries_and_srgb_round_trip(self):
        # D65 / 2° observer sRGB primaries.
        rgb = np.eye(3, dtype=np.float32).reshape((1, 3, 3))
        expected = [[53.2408, 80.0925, 67.2032], [87.7347, -86.1827, 83.1793],
                    [32.2970, 79.1875, -107.8602]]
        np.testing.assert_allclose(lab(rgb)[0], expected, atol=.0002)
        np.testing.assert_allclose(srgb(LINEAR)*255., np.arange(256), atol=.0001)

    def test_ssim_single_window(self):
        y, x = np.mgrid[-5:6, -5:6].astype(float)
        a, b = (x+5)/10., (x*y+25)/50.
        w = np.exp(-(x*x+y*y)/(2*1.5**2))
        w /= w.sum()
        ma, mb = np.sum(w*a), np.sum(w*b)
        va, vb = np.sum(w*(a-ma)**2), np.sum(w*(b-mb)**2)
        cov = np.sum(w*(a-ma)*(b-mb))
        expected = (2.*ma*mb+.0001)/(ma*ma+mb*mb+.0001)*(2.*cov+.0009)/(va+vb+.0009)
        self.assertAlmostEqual(ssim(a,b), expected, places=12)
        self.assertAlmostEqual(ssim(b,a), expected, places=12)

    def test_reject_invalid_image_pairs(self):
        with self.assertRaises(ValueError):
            ssim(self.black[:10,:,0], self.black[:10,:,0])
        with self.assertRaises(ValueError):
            ssim(self.black[...,0], self.black[:-1,:,0])
        with self.assertRaises(ValueError):
            ColourPair(self.white, self.black.astype(float))
        with self.assertRaises(ValueError):
            ColourPair(self.white, self.black[:12])

    def test_material_match_and_missing_surface(self):
        names = [dict(name='',shader='sky'), dict(name='a',shader='surface'),
                 dict(name='b',shader='glazing')]
        palette = {'a':[.5,0.,0.], 'b':[0.,0.,1.]}
        ref = np.array([[0,1],[1,2]],dtype=np.uint16)
        # Linear red .5 encodes to 188. A 2-code difference is allowed, 3 is rejected.
        encoded = np.array([[[0,0,0],[186,0,0]],[[191,0,0],[0,0,0]]],np.uint8)
        hit = material_ids(ref,names,palette,encoded)
        np.testing.assert_array_equal(hit, [[False, True],[False,False]])
        pair = ColourPair(self.black[:2,:2], self.white[:2,:2])
        row = pair.by_material(ref,names,hit)
        self.assertEqual([(r['source_pixels'],r['pixels']) for r in row], [(2,1),(1,0)])
        self.assertAlmostEqual(row[1]['projected_delta_e76'], 100., places=4)
        self.assertNotIn('delta_e76', row[1])
        self.assertTrue(material_ids(ref,names,palette,None) is None)
        with self.assertRaises(ValueError):
            material_ids(ref,names,palette,encoded[:1])

    def test_label_colours(self):
        depth = np.array([[0.,100.,100.,100.,1.,0.]])
        actual = np.array([[0.,100.5,101.,105.,0.,5.]])
        expected = [[14,22,35],[39,121,119],[252,180,72],[240,76,63],[238,60,199],[82,208,251]]
        np.testing.assert_array_equal(depth_error_map(depth,actual)[0], expected)
        masks = {'sky':0, 'foliage':1, 'glazing':2, 'water':3, 'surface':4}
        sun = np.array([[0,1,2,0,1,1,2]],dtype=np.uint8)
        types = np.array([[4,4,4,0,1,2,3]],dtype=np.uint8)
        self.assertEqual(len(np.unique(group_map(masks,types,sun)[0],axis=0)), 7)


class Geometry(unittest.TestCase):
    def setUp(self):
        self.depth = np.full((24,32),2.,dtype=np.float32)
        self.depth[:,16:] = 40.
        self.none = np.zeros_like(self.depth,bool)

    def check(self,game):
        return depth_metrics(self.depth,game,self.none,self.none,~self.none)

    def test_ordering_and_building_edges(self):
        m = self.check(self.depth)
        self.assertEqual(m['all_shared']['pixels'], 768)
        self.assertEqual(m['opaque_interior']['pixels'], 720)
        self.assertEqual(m['ordering']['pairs'], 192)
        self.assertEqual(m['ordering']['correct_fraction'], 1.)
        self.assertEqual(m['building_boundaries']['f1'], 1.)
        self.assertEqual(m['all_shared']['within_2cm'], 1.)
        reversed_m = self.check(self.depth[:,::-1])
        self.assertEqual(reversed_m['ordering']['correct_fraction'], 0.)
        self.assertEqual(reversed_m['building_boundaries']['f1'], 1.)
        self.assertEqual(reversed_m['all_shared']['below_1pct'], 0.)

    def test_depth_sky_invalid_and_empty(self):
        shot = np.zeros_like(self.depth)
        m = self.check(shot)
        self.assertEqual(m['reference_missing'], 1.)
        self.assertEqual(m['all_shared']['pixels'], 0)
        self.assertIsNone(m['ordering']['correct_fraction'])
        self.assertIsNone(m['depth_boundaries']['f1'])
        for bad in [np.inf,np.nan,-.0001]:
            shot[0,1] = bad
            with self.assertRaises(ValueError):self.check(shot)
        with self.assertRaises(ValueError):self.check(self.depth[:,:-1])

    def test_outline_tolerance(self):
        left = self.none.copy()
        left[:,3] = True
        self.assertEqual(boundary_scores(left,np.roll(left,2,axis=1))['f1'], 1.)
        self.assertEqual(boundary_scores(left,np.roll(left,3,axis=1))['f1'], 0.)
        self.assertIsNone(boundary_scores(left,self.none)['f1'])


class Optics(unittest.TestCase):
    def test_axis_change_and_determinant(self):
        np.testing.assert_allclose(C@np.array([2.,3.,4.]), [2.,4.,-3.])
        self.assertEqual(np.linalg.det(C), 1.)
        cam = {'basis':C.T.tolist()}
        np.testing.assert_allclose(world_to_camera(cam)@C, np.diag([1.,-1.,-1.]))

    def test_shift_parallel_and_perspective(self):
        lens = dict(near=.2,far=200.,kind='PERSP',shift=[.25,-.125],lens=36.,
                    sensor_width=36.,sensor_height=24.,sensor_fit='AUTO',scale=4.)
        for w,h in [(200,100),(100,200)]:
            for mode in ['PERSP','ORTHO']:
                row = camera_optics({**lens,'kind':mode},w,h)
                self.assertEqual(row['principal_px'], [w/2-50.,h/2-25.])
                self.assertEqual(row['type'], 'orthogonal' if mode=='ORTHO' else 'frustum')
                scale = 50. if mode=='ORTHO' else 200.
                self.assertEqual(row['pixels_per_unit'], scale)
                mat = np.array(row['matrix'])
                for z,d in [(.2,-1.),(200.,1.)]:
                    point = mat@np.array([0.,0.,-z,1.])
                    x,y,clip = point[:3]/point[3]
                    np.testing.assert_allclose([(x+1)*w/2,(1-y)*h/2],row['principal_px'])
                    self.assertAlmostEqual(clip,d)
        for broken in [dict(near=0.),dict(far=.1),dict(kind='PANO'),dict(sensor_fit='bad')]:
            with self.assertRaises(ValueError):camera_optics({**lens,**broken},200,100)


class Projection(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.lib = native(ROOT/'.work'/'geometry_check')
        cls.cam = dict(type='perspective',width=16,height=12,near=.25,far=12.,
                       optics=dict(principal_px=[8.,6.],pixels_per_unit=8.))

    def draw(self,vertices,triangles,slots=(9,),shadow=False,options=None,change=None):
        points = np.zeros((len(vertices),12),dtype='<f4')
        points[:,:3] = vertices
        faces = np.array(triangles,dtype='<u4')
        stream = np.frombuffer(points.tobytes()+faces.tobytes(),dtype=np.uint8)
        row = [0,len(vertices),len(triangles),0,len(slots),47]
        if change:
            for key,value in change.items():row[key] = value
        rows = np.asarray([row],dtype='<u8')
        matrices = np.eye(3,4,dtype='<f8').reshape(1,3,4)
        return project(self.lib,stream,rows,matrices,np.asarray(slots,dtype='<u4'),
                       {**self.cam,**(options or {})},shadow)

    def test_square_footprint_and_parallel_projection(self):
        corners = [[-1,-1,2],[1,-1,2],[1,1,2],[-1,1,2]]
        faces = [[0,1,2,0],[0,2,3,0]]
        frame = self.draw(corners,faces)
        expected = np.zeros((12,16),bool)
        expected[2:10,4:12] = True
        for k,value in [('depth',2.),('front',2.),('material',9),('owner',47)]:
            np.testing.assert_array_equal(frame[k],expected*value)
        orthogonal = self.draw(corners,faces,options={'type':'orthogonal'})
        self.assertTrue((orthogonal['depth']==2.).all())
        clipped = self.draw(corners,faces,options={'far':1.9})
        self.assertFalse(clipped['depth'].any())

    def test_transparent_front_and_solar_visibility(self):
        verts = [[-12,-12,d] for d in [2.,4.]]
        verts += [[12,-12,d] for d in [2.,4.]]
        verts += [[0,12,d] for d in [2.,4.]]
        for order in [0,1]:
            faces = [[0,2,4,0],[5,3,1,1]][::1 if order else -1]
            frame = self.draw(verts,faces,[ALPHA|6,7])
            self.assertTrue((frame['material']==6).all())
            self.assertTrue((frame['front']==2.).all())
            self.assertTrue((frame['depth']==4.).all())
            shadow = self.draw(verts,faces,[ALPHA|6,7],True)
            np.testing.assert_array_equal(shadow['depth'],frame['depth'])

    def test_perspective_depth_and_near_clip(self):
        # Plane z = 2 + x/2, viewed through x/z = (column+.5-cx)/f.
        v = [[-2,-3,1],[2,-3,3],[2,3,3],[-2,3,1]]
        frame = self.draw(v,[[0,1,2,0],[0,2,3,0]])
        y,x = np.nonzero(frame['depth'])
        expected = 2./(1.-.5*(x+.5-8.)/8.)
        np.testing.assert_allclose(frame['depth'][y,x],expected,rtol=1.e-6)
        self.assertGreater(len(x),120)
        clipped = self.draw([[-2,-2,2],[2,-2,2],[0,1,-.3]],[[0,1,2,0]])
        z = clipped['depth']
        self.assertTrue((z>0).any())
        self.assertTrue((z[z>0]>=.25).all())
        self.assertTrue((z[z>0]<=2.).all())

    def test_invalid_counts_indices_and_clip_planes(self):
        v = [[-1,-1,2],[1,-1,2],[1,1,2]]
        for face,change in [([0,1,3,0],None),([0,1,2,1],None),([0,1,2,0],{0:4}),
                            ([0,1,2,0],{1:6}),([0,1,2,0],{4:5})]:
            with self.assertRaisesRegex(ValueError,'projection error'):
                self.draw(v,[face],change=change)
        with self.assertRaisesRegex(ValueError,'projection error 1'):
            self.draw(v,[[0,1,2,0]],options={'near':13.})


if __name__ == '__main__':
    unittest.main(verbosity=2)

