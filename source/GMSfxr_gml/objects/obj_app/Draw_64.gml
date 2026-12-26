if (testing) {
    draw_clear(#22262e);
    draw_set_colour(c_white);
    draw_set_font(-1);
    draw_text(20, 20, "GMSfxr self-test: " + global.test.title + "\npassed " + string(global.test.pass) + ", failed " + string(global.test.fail));
    exit;
}
demo_draw();
// -shots: a picture of the demo for the README, then quit
if (!global.demo.shots) exit;
shot_step++;
if (shot_step == 30) {
    // the demo draws on the GUI layer, which isn't in application_surface: draw it again into a surface of its own
    var sf = surface_create(display_get_gui_width(), display_get_gui_height());
    surface_set_target(sf);
    draw_clear(c_black);
    demo_draw();
    surface_reset_target();
    surface_save(sf, "gmsfxr_shot.png");
    surface_free(sf);
}
if (shot_step == 32) game_end();
