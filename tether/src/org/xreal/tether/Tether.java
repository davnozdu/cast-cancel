package org.xreal.tether;

import android.os.Binder;
import android.os.IBinder;
import android.os.Parcel;
import java.lang.reflect.Field;
import java.lang.reflect.Method;

/**
 * Starts or stops Ethernet tethering through the tethering service binder.
 * Run as root: app_process -cp tether.dex / org.xreal.tether.Tether start|stop
 * Prints the result code (0 = TETHER_ERROR_NO_ERROR) and exits with it.
 */
public class Tether {
    static final int TETHERING_ETHERNET = 5;

    static final class Listener extends Binder {
        final Object lock = new Object();
        Integer result;

        @Override
        protected boolean onTransact(int code, Parcel data, Parcel reply, int flags) {
            if (code == 1) { // IIntResultListener.onResult(int)
                data.enforceInterface("android.net.IIntResultListener");
                synchronized (lock) { result = data.readInt(); lock.notifyAll(); }
                return true;
            }
            return false;
        }

        Integer await(long ms) throws InterruptedException {
            long end = System.currentTimeMillis() + ms;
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

    static void set(Object o, String name, Object v) {
        try { Field f = o.getClass().getField(name); f.set(o, v); } catch (Exception ignored) { }
    }

    static Method find(Class<?> c, String name) {
        for (Method m : c.getMethods()) if (m.getName().equals(name)) return m;
        throw new IllegalStateException("no method " + name);
    }

    static int call(Object conn, boolean start, String pkg) throws Exception {
        Listener l = new Listener();
        Object listener = Class.forName("android.net.IIntResultListener$Stub")
                .getMethod("asInterface", IBinder.class).invoke(null, l);
        Method m = find(conn.getClass(), start ? "startTethering" : "stopTethering");
        Class<?>[] p = m.getParameterTypes();
        Object[] args = new Object[p.length];
        int strings = 0;
        for (int i = 0; i < p.length; i++) {
            String n = p[i].getName();
            if (n.equals("android.net.TetheringRequestParcel")) {
                Object req = p[i].newInstance();
                set(req, "tetheringType", TETHERING_ETHERNET);
                set(req, "exemptFromEntitlementCheck", true);
                set(req, "showProvisioningUi", false);
                set(req, "connectivityScope", 1); // CONNECTIVITY_SCOPE_GLOBAL
                args[i] = req;
            } else if (n.equals("int")) {
                args[i] = TETHERING_ETHERNET;
            } else if (n.equals("java.lang.String")) {
                args[i] = strings++ == 0 ? pkg : null;
            } else if (n.equals("android.net.IIntResultListener")) {
                args[i] = listener;
            }
        }
        m.invoke(conn, args);
        Integer r = l.await(5000);
        return r == null ? -1 : r;
    }

    public static void main(String[] a) throws Exception {
        boolean start = a.length == 0 || !a[0].equals("stop");
        IBinder b = (IBinder) Class.forName("android.os.ServiceManager")
                .getMethod("getService", String.class).invoke(null, "tethering");
        if (b == null) { System.out.println("no tethering service"); System.exit(2); }
        Object conn = Class.forName("android.net.ITetheringConnector$Stub")
                .getMethod("asInterface", IBinder.class).invoke(null, b);
        int r = -1;
        for (String pkg : new String[] {"root", "com.android.shell", "android"}) {
            r = call(conn, start, pkg);
            System.out.println((start ? "start" : "stop") + " pkg=" + pkg + " result=" + r);
            if (r == 0) break;
        }
        System.exit(r == 0 ? 0 : 1);
    }
}
