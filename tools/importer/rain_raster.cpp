// Conservative top-down architecture raster. Inputs use Godot (X, up, Z) metres.
// A higher surface always wins. Façades that are edge-on do not fill courtyards.
#include <algorithm>
#include <cmath>
#include <cstdint>
#ifdef _WIN32
#define EXPOSE extern "C" __declspec(dllexport)
#else
#define EXPOSE extern "C"
#endif
EXPOSE void project(float* map, int w, int h, const float* rect, const float* v, const int* i, int tris) {
    for(int k=0; k<tris; ++k) {
        auto a=v+3*i[3*k], b=v+3*i[3*k+1], c=v+3*i[3*k+2];
        double x=(a[0]-rect[0])*w/rect[2]-.5, z=(a[2]-rect[1])*h/rect[3]-.5;
        double dx=(b[0]-a[0])*w/rect[2], dz=(b[2]-a[2])*h/rect[3];
        double ex=(c[0]-a[0])*w/rect[2], ez=(c[2]-a[2])*h/rect[3];
        double area=dx*ez-ex*dz;
        if(std::abs(area)<1.e-9)continue;
        int left=std::max(0,(int)std::ceil(x+std::min({0.,dx,ex})-.0001));
        int top=std::max(0,(int)std::ceil(z+std::min({0.,dz,ez})-.0001));
        int right=std::min(w-1,(int)std::floor(x+std::max({0.,dx,ex})+.0001));
        int bottom=std::min(h-1,(int)std::floor(z+std::max({0.,dz,ez})+.0001));
        double inv=1./area;
        for(int j=top;j<=bottom;++j)for(int l=left;l<=right;++l) {
            double u=((l-x)*ez-(j-z)*ex)*inv, t=((j-z)*dx-(l-x)*dz)*inv;
            if(u<-.00001||t<-.00001||u+t>1.00001)continue;
            float y=(float)(a[1]+u*(b[1]-a[1])+t*(c[1]-a[1]));
            map[j*w+l]=std::max(map[j*w+l],y);
        }
    }
}
