// ##### extgen :: Auto-generated file do not edit!! #####

// #####################################################################
// # Macros
// #####################################################################

// #####################################################################
// # Enums
// #####################################################################

// #####################################################################
// # Constructors
// #####################################################################

// #####################################################################
// # Codecs
// #####################################################################

// #####################################################################
// # Functions
// #####################################################################

// Skipping function __sfxr_native_version (no wrapper is required)


// Skipping function __sfxr_native_ready (no wrapper is required)


/**
 * @param {Id.Buffer} _params
 * @param {Id.Buffer} _out
 * @param {Real} _out_size
 * @returns {Real}
 */
function __sfxr_native_render(_params, _out, _out_size)
{
    var __available__ = __GMSfxr_is_available();
    if (!__available__) return;

    var __args_buffer__ = __ext_core_get_args_buffer();

    // param: _params, type: Buffer
    if (!buffer_exists(_params)) show_error($"{_GMFUNCTION_} :: _params expected Id.Buffer", true);
    __GMSfxr_queue_buffer(buffer_get_address(_params), buffer_get_size(_params));

    // param: _out, type: Buffer
    if (!buffer_exists(_out)) show_error($"{_GMFUNCTION_} :: _out expected Id.Buffer", true);
    __GMSfxr_queue_buffer(buffer_get_address(_out), buffer_get_size(_out));

    // param: _out_size, type: Float64
    if (!is_numeric(_out_size)) show_error($"{_GMFUNCTION_} :: _out_size expected number", true);
    buffer_write(__args_buffer__, buffer_f64, _out_size);

    var __return_value__ = ____sfxr_native_render(buffer_get_address(__args_buffer__), buffer_tell(__args_buffer__));

    return __return_value__;
}

/// @ignore
function __GMSfxr_get_decoders()
{
    static __decoders__ = [];
    return __decoders__;
}
/// @ignore
function __GMSfxr_is_available()
{
    static __available__ = extension_exists("GMSfxr");
    return __available__;
}
// #####################################################################
// # Exports
// #####################################################################

#export __sfxr_native_render
