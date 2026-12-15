package sfs3.client.entities.data;
@:expose("SFS3.Vec3DInt")
class Vec3DInt extends Vec3D<Int> {
    public function new(ix:Int = 0, iy:Int = 0, iz:Int = 0)
    {
        super(ix, iy, iz);
        useFloat = false;
    }
}
