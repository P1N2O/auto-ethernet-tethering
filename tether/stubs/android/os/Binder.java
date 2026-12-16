package android.os;

/** Compile-time stub — the real class is on the device boot classpath. */
public class Binder implements IBinder {
    protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) {
        return false;
    }
    public boolean transact(int code, Parcel data, Parcel reply, int flags) {
        return false;
    }
}