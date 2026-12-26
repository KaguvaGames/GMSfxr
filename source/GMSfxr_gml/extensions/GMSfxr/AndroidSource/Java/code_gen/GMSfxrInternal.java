package ${YYAndroidPackageName};
import static com.gamemaker.ExtensionCore.ExtBridge.GMSfxrBridge.*;
import java.lang.String;
import java.nio.ByteBuffer;

public class GMSfxrInternal extends RunnerSocial {
    public double __EXT_NATIVE__GMSfxr_queue_buffer(ByteBuffer __arg_buffer, double __arg_buffer_length)
    {
        return __EXT_JNI__GMSfxr_queue_buffer(__arg_buffer, __arg_buffer_length);
    }
    public String __EXT_NATIVE____sfxr_native_version()
    {
        return __EXT_JNI____sfxr_native_version();
    }
    public double __EXT_NATIVE____sfxr_native_ready()
    {
        return __EXT_JNI____sfxr_native_ready();
    }
    public double __EXT_NATIVE____sfxr_native_render(ByteBuffer __arg_buffer, double __arg_buffer_length)
    {
        return __EXT_JNI____sfxr_native_render(__arg_buffer, __arg_buffer_length);
    }
}