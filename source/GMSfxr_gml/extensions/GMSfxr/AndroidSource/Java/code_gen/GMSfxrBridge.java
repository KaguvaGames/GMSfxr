package com.gamemaker.ExtensionCore.ExtBridge;
import java.lang.String;
import java.nio.ByteBuffer;
import ${YYAndroidPackageName}.GMExtUtils;

public final class GMSfxrBridge {
    static {
        // this is the extension lib name
        System.loadLibrary("GMSfxr");
        nativeRegister();
    }
    // this registers the native functions on the C++ layer
    private static native void nativeRegister();

    public static String __EXT_JAVA__GetExtensionOption(String extName, String optName)
    {
        return GMExtUtils.GetExtensionOption(extName, optName);
    }

    public static native double __EXT_JNI__GMSfxr_queue_buffer(ByteBuffer __arg_buffer, double __arg_buffer_length);
    public static native String __EXT_JNI____sfxr_native_version();
    public static native double __EXT_JNI____sfxr_native_ready();
    public static native double __EXT_JNI____sfxr_native_render(ByteBuffer __arg_buffer, double __arg_buffer_length);
}