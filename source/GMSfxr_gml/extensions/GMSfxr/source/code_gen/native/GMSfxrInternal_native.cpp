// ##### extgen :: Auto-generated file do not edit!! #####

#include "GMSfxrInternal_native.h"
#include "GMSfxrInternal_exports.h"

using namespace gm_structs;
using namespace gm::wire::codec;

static std::queue<gm::wire::GMBuffer> __buffer_queue;

// Internal function used for queueing buffers to native code
GMEXPORT double __EXT_NATIVE__GMSfxr_queue_buffer(char* __arg_buffer, double __arg_buffer_length)
{
    gm::wire::GMBuffer __buff{__arg_buffer, static_cast<uint64_t>(__arg_buffer_length)};
    __buffer_queue.push(__buff);

    return 1.0;
}

GMEXPORT char* __EXT_NATIVE____sfxr_native_version()
{
    static std::string __result;
    __result = __sfxr_native_version();
    return (char*)__result.c_str();
}

GMEXPORT double __EXT_NATIVE____sfxr_native_ready()
{
    auto&& __result = __sfxr_native_ready();
    return static_cast<double>(__result);
}

GMEXPORT double __EXT_NATIVE____sfxr_native_render(char* __arg_buffer, double __arg_buffer_length)
{
    gm::byteio::BufferReader __br{__arg_buffer, static_cast<size_t>(__arg_buffer_length)};

    // field: params, type: Buffer
    gm::wire::GMBuffer params = __buffer_queue.front();
    __buffer_queue.pop();

    // field: out, type: Buffer
    gm::wire::GMBuffer out = __buffer_queue.front();
    __buffer_queue.pop();

    // field: out_size, type: Float64
    double out_size = gm::wire::codec::readValue<double>(__br);

    auto&& __result = __sfxr_native_render(params, out, out_size);
    return static_cast<double>(__result);
}

