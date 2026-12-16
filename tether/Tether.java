package org.ethauto.tether;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import java.lang.reflect.Field;
import java.lang.reflect.Method;

/**
 * Starts Ethernet tethering by calling the framework's tethering service
 * binder directly. Run as root:
 *
 *   CLASSPATH=tether.dex app_process / org.ethauto.tether.Tether start
 *
 * Android has no shell command that does this (cmd tethering / cmd
 * connectivity do not implement startTethering), so we drive
 * ITetheringConnector.startTethering(TETHERING_ETHERNET) ourselves.
 * Root (uid 0) passes the tethering service's permission checks.
 *
 * TETHERING_ETHERNET = 5 (android.net.TetheringManager).
 * Missing parcel fields on older Android versions are simply skipped.
 */
public final class Tether {
    public static final int TETHERING_ETHERNET = 5;
    public static final long RESULT_TIMEOUT_MS = 5000;

    static final String[] RESULT_NAMES = {
        "no error", "unknown iface", "service unavailable", "unsupported",
        "unavailable iface", "internal error", "iface error",
        "entitlement unknown", "provisioning failed", "master error",
        "iface count error", "inactive iface", "provisioning in progress",
        "", "", "no change tethering permission",
        "no access tethering permission", "provisioning dun not allowed",
        "disabled", "unknown type"
    };

    static String resultName(int code) {
        if (code >= 0 && code < RESULT_NAMES.length && !RESULT_NAMES[code].isEmpty()) {
            return RESULT_NAMES[code];
        }
        return "";
    }

    /** Receives IIntResultListener.onResult(int) from the tethering service. */
    static final class ResultListener extends Binder {
        static final int TRANSACTION_onResult = 1;

        final Object lock = new Object();
        Integer result;

        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) {
            if (code == TRANSACTION_onResult) {
                data.enforceInterface("android.net.IIntResultListener");
                synchronized (lock) {
                    result = data.readInt();
                    lock.notifyAll();
                }
                return true;
            }
            return super.onTransact(code, data, reply, flags);
        }

        Integer await(long timeoutMs) throws InterruptedException {
            long end = System.currentTimeMillis() + timeoutMs;
            synchronized (lock) {
                while (result == null) {
                    long left = end - System.currentTimeMillis();
                    if (left <= 0) break;
                    lock.wait(left);
                }
                return result;
            }
        }
    }

    /** Set a public field by name; ignore fields absent on this Android version. */
    static void setField(Object o, String name, Object value) {
        try {
            Field f = o.getClass().getField(name);
            f.set(o, value);
        } catch (Exception ignored) {
            // Field does not exist on this platform version — fine.
        }
    }

    static Method findMethod(Class<?> c, String name) {
        for (Method m : c.getMethods()) {
            if (m.getName().equals(name)) return m;
        }
        throw new IllegalStateException("no method " + name);
    }

    /**
     * Invoke startTethering/stopTethering on the ITetheringConnector and wait
     * for the result code. Returns the result, or -1 on timeout.
     */
    static int call(Object connector, boolean start, String pkg) throws Exception {
        ResultListener listener = new ResultListener();
        Object iListener = Class.forName("android.net.IIntResultListener$Stub")
                .getMethod("asInterface", IBinder.class)
                .invoke(null, listener);

        Method m = findMethod(connector.getClass(), start ? "startTethering" : "stopTethering");
        Class<?>[] params = m.getParameterTypes();
        Object[] args = new Object[params.length];
        int stringIndex = 0;
        for (int i = 0; i < params.length; i++) {
            String n = params[i].getName();
            if (n.equals("android.net.TetheringRequestParcel")) {
                Object request = params[i].newInstance();
                setField(request, "tetheringType", Integer.valueOf(TETHERING_ETHERNET));
                setField(request, "exemptFromEntitlementCheck", Boolean.TRUE);
                setField(request, "showProvisioningUi", Boolean.FALSE);
                setField(request, "connectivityScope", Integer.valueOf(1)); // GLOBAL
                args[i] = request;
            } else if (n.equals("int")) {
                args[i] = Integer.valueOf(TETHERING_ETHERNET);
            } else if (n.equals("java.lang.String")) {
                args[i] = stringIndex++ == 0 ? pkg : "";
            } else if (n.equals("android.net.IIntResultListener")) {
                args[i] = iListener;
            }
        }
        m.invoke(connector, args);
        Integer r = listener.await(RESULT_TIMEOUT_MS);
        return r == null ? -1 : r;
    }

    public static void main(String[] args) throws Exception {
        boolean start = args.length == 0 || !args[0].equals("stop");

        IBinder service = (IBinder) Class.forName("android.os.ServiceManager")
                .getMethod("getService", String.class)
                .invoke(null, "tethering");
        if (service == null) {
            System.out.println("error: no 'tethering' service (Android < 11?)");
            System.exit(3);
        }
        Object connector = Class.forName("android.net.ITetheringConnector$Stub")
                .getMethod("asInterface", IBinder.class)
                .invoke(null, service);

        // Try package names the tethering service may associate with a
        // privileged caller. uid 0 passes the permission checks regardless.
        int result = -1;
        for (String pkg : new String[] {"root", "com.android.shell", "android"}) {
            result = call(connector, start, pkg);
            System.out.println((start ? "start" : "stop") + " pkg=" + pkg
                    + " result=" + result + (resultName(result).isEmpty() ? "" : " (" + resultName(result) + ")"));
            if (result == 0) break;
        }
        System.exit(result == 0 ? 0 : 1);
    }
}