// FFXIV camera stick case: KY-023 joystick + RP2040-Zero
// Sits on the desk just left of the Nova Kine, right side flush against it (double-sided tape).
//
// Model frame: origin = centre of the joystick shaft at desk level.
//   x = toward the Nova Kine (right), y = away from you (back), z = up.
//
// Parts (set `part`, or use the exported STLs):
//   "base"       floor + walls, pegs for the joystick board, cradle for the RP2040-Zero
//   "front_lid"  low lid around the stick; front hook goes into the front wall, back edge is
//                clamped by the rear cap
//   "rear_cap"   tall back section (matches the Nova Kine's height); 2x M3 screws hold
//                everything together
//   "assembly"   preview only
//
// Hardware: 2x M3 screws, 10-12 mm, self-tapping into the base columns.
// Before assembly: trim the solder points under the joystick board to about 1 mm.

part = "assembly";

/* ---------- MEASURED (Gary, Dec 10 2026) ---------- */
jb_len        = 34.4;   // joystick board, front-back (header edge at the back)
jb_wid        = 26.3;   // joystick board, left-right
jb_t          = 1.21;   // board thickness (measured, v3)
hole_d        = 2.94;
hole_from_hdr = 4.74;   // hole centre to the header-pin edge
hole_sp_len   = 26.12;  // hole spacing front-back
hole_sp_wid   = 20.2;   // hole spacing left-right (assumed centred on the board)
stick_from_hdr= 16.90;  // shaft centre to the header-pin edge
stick_from_nk = 11.50;  // shaft centre to the board edge facing the Nova Kine
plug_reach    = 14.79;  // header edge to the end of the jumper plugs
cap_d         = 25.92;  // wide base of the thumb cap
cap_low       = 5.31;   // lowest point of the cap above the board bottom, at full tilt
nk_gap        = 10;     // board edge to the Nova Kine
nk_back       = 74.5;   // header edge to the Nova Kine's far edge
nk_h          = 24.7;   // Nova Kine side height
rp_len        = 23.5;   // RP2040-Zero (Waveshare spec)
rp_wid        = 18.0;
rp_t          = 1.2;    // PCB thickness (assumed; slots allow up to ~1.6)
rp_usb_h      = 3.2;    // USB-C receptacle height above the PCB
rp_stack      = 20.88;  // top of USB port to the end of the jumper plugs

/* ---------- design choices ---------- */
clr       = 0.4;    // gap around boards
floor_t   = 1.8;    // floor under the joystick board
pocket_d  = 1.0;    // recess under the board for trimmed solder points
wall      = 2.0;
front_wall= 3.5;    // thicker: holds the front lid's hook
lid_t     = 2.0;
front_in  = 8.0;    // inside height of the low section, above the board bottom
sweep     = 16.8;   // clear radius around the shaft for the swinging cap
corner_r  = 2.0;
step_t    = 3.0;    // thickness of the rear cap's front wall
peg_d     = 2.8;    // v3: snug in the 2.94 mm holes
peg_above = 1.5;    // v3: pegs stick up this far above the board
pilot_d   = 2.6;    // M3 self-tap pilot
screw_d   = 3.4;
head_d    = 6.6;    // counterbore for the screw head
head_h    = 2.4;
pad_h     = 2.0;    // extra thickness under the rear cap at each screw
cap_press = 0.25;
post_press= 0.2;    // front lid's corner posts squeeze the joystick board down by this much (v2)   // rear cap's front wall overlaps the front lid by this much, for clamping (v2)
usb_hole  = [7.8, 13.2];   // plug overmold opening (x, z): plug goes in sideways
$fn = 64;

/* ---------- derived ---------- */
bx0 = -(jb_wid - stick_from_nk);  bx1 = stick_from_nk;      // board x
by1 = stick_from_hdr;             by0 = by1 - jb_len;       // board y (by1 = header edge)
bcx = (bx0 + bx1) / 2;
holes = [for (sx=[-1,1], hy=[by1-hole_from_hdr, by1-hole_from_hdr-hole_sp_len])
            [bcx + sx*hole_sp_wid/2, hy]];

x_in_l  = -sweep;               x_out_l = x_in_l - wall;
x_out_r = bx1 + nk_gap;         x_in_r_f = sweep;   x_in_r_b = x_out_r - wall;
y_in_f  = min(by0 - clr, -sweep);  y_out_f = y_in_f - front_wall;
y_out_b = by1 + nk_back;        y_in_b  = y_out_b - wall;
y_step  = by1 + plug_reach + 1.5;  y_rear = y_step + step_t;

z_board = floor_t;
z_fwall = z_board + front_in;          // top of the low walls = underside of the front lid
z_ftop  = z_fwall + lid_t;
z_top   = nk_h;
z_rwall = z_top - lid_t;               // top of the tall walls = underside of the rear cap
z_col   = z_rwall - pad_h;             // top of the screw columns

// RP2040-Zero standing on its header edge, USB-C toward the back wall, plugs toward +x
rp_face = x_in_l + 6.0;                // component face (USB side faces -x)
rp_x0 = rp_face;  rp_x1 = rp_face + rp_t;
rp_y1 = y_in_b - 0.3;  rp_y0 = rp_y1 - rp_len;
usb_cx = rp_face - rp_usb_h/2;  usb_cz = z_board + rp_wid/2;

// screw columns: left one ahead of the RP2040, right one in the back corner
col_l = [x_in_l + 3.2, (y_rear + rp_y0)/2 - 2];
col_r = [x_in_r_b - 3.2, y_in_b - 3.2];

assert(z_board + cap_low > z_board + jb_t + 1, "cap swing gets too close to the board");
assert(rp_x1 + (rp_stack - rp_usb_h - rp_t) < x_in_r_b - 6, "not enough room for the RP2040 plugs");
assert(z_board + rp_wid < z_rwall - 1.5, "RP2040 too tall for the rear section");

/* ---------- helpers ---------- */
module footprint(inset=0) {
    offset(r=corner_r - inset) offset(delta=-corner_r)
        translate([x_out_l, y_out_f]) square([x_out_r - x_out_l, y_out_b - y_out_f]);
}
module box(x0, x1, y0, y1, z0, z1) { translate([x0, y0, z0]) cube([x1-x0, y1-y0, z1-z0]); }
module rrect_x(w, h, r) { offset(r) square([w-2*r, h-2*r], center=true); }

/* ===================== BASE ===================== */
module base() {
    difference() {
        intersection() {
            linear_extrude(z_rwall) footprint();
            union() {
                box(x_out_l-1, x_out_r+1, y_out_f-1, y_rear, 0, z_fwall);       // low section
                box(x_out_l-1, x_out_r+1, y_rear, y_out_b+1, 0, z_rwall);       // tall section
            }
        }
        // cavities
        box(x_in_l, x_in_r_f, y_in_f, y_rear + 0.01, z_board, z_rwall + 1);
        box(x_in_l, x_in_r_b, y_step, y_in_b, z_board, z_rwall + 1);
        // pocket for trimmed solder points under the joystick board
        box(bx0 + 0.8, bx1 - 0.8, by0 + 0.8, by1 - 0.8, z_board - pocket_d, z_board + 0.01);
        // groove for the front lid's hook
        box(-8.5, 8.5, y_in_f - 1.5, y_in_f + 0.01, z_fwall - 3.6, z_fwall - 1.4);
        // USB-C opening in the back wall
        translate([usb_cx, y_in_b - 1, usb_cz]) rotate([-90, 0, 0])
            linear_extrude(wall + 2) rrect_x(usb_hole[0], usb_hole[1], 2);
    }
    // board pads + pegs
    for (h = holes) translate([h[0], h[1], 0]) {
        cylinder(d = 5.5, h = z_board);
        cylinder(d = peg_d, h = z_board + jb_t + peg_above - 0.4);
        translate([0, 0, z_board + jb_t + peg_above - 0.4]) cylinder(d1 = peg_d, d2 = peg_d - 0.6, h = 0.4);
    }
    // RP2040: stands on its header edge (header strip + plugs rest on the floor, plugs toward +x).
    // No side rails (v2): they hit the header strip and pin ends. Held by the USB slot,
    // the end stop and the rear cap's rib on its top edge.
    // v3: holder at the board's front end. Solid in front of the board; above the header
    // strip it wraps 1 mm around the board's end with a slot.
    rp_slot = [rp_x0 - 0.3, rp_x1 + 0.3];
    difference() {
        union() {
            box(rp_x0 - 2.2, rp_x1 + 2.2, rp_y0 - 2.8, rp_y0 - 0.2, z_board - 0.01, z_board + 16);
            box(rp_x0 - 2.2, rp_x1 + 2.2, rp_y0 - 0.21, rp_y0 + 1.0, z_board + 3.2, z_board + 16);
        }
        box(rp_slot[0], rp_slot[1], rp_y0 - 0.3, rp_y0 + 1.1, z_board + 3.2, z_board + 17);
    }
    // screw columns
    difference() {
        union() {
            box(x_out_l + 0.5, col_l[0] + 3.3, col_l[1] - 3.3, col_l[1] + 3.3, 0, z_col);
            box(col_r[0] - 3.3, x_out_r - 0.5, col_r[1] - 3.3, y_out_b - 0.5, 0, z_col);
        }
        for (c = [col_l, col_r]) translate([c[0], c[1], z_col - 11]) cylinder(d = pilot_d, h = 12);
    }
}

/* ===================== FRONT LID ===================== */
module front_lid() {
    difference() {
        intersection() {
            linear_extrude(z_ftop) footprint();
            box(x_out_l-1, x_out_r+1, y_out_f-1, y_rear, z_fwall, z_ftop);
        }
        // opening for the stick, chamfered on top
        translate([0, 0, z_fwall - 1]) cylinder(r = sweep, h = lid_t + 2);
        translate([0, 0, z_ftop - 0.8]) cylinder(r1 = sweep, r2 = sweep + 1.2, h = 0.81);
    }
    // posts that hold the joystick board down at its four corners
    for (x = [bx0 + 1.2, bx1 - 1.2], y = [by0 + 1.2, by1 - 1.2])
        translate([x, y, z_board + jb_t - post_press])                 // v2: press into the board
            cylinder(d = 2.4, h = z_fwall - z_board - jb_t + post_press + 0.01);
    // locating skirts inside the side walls (v2): stop the lid sliding sideways.
    // Kept away from the middle so the tilted cap can't touch them.
    sk_t = 1.2; sk_h = 2.2; sk_c = 0.25;
    for (yr = [[y_in_f + sk_c, -9], [9, y_step - 0.5]]) {
        box(x_in_l + sk_c, x_in_l + sk_c + sk_t, yr[0], yr[1], z_fwall - sk_h, z_fwall + 0.01);
        box(x_in_r_f - sk_c - sk_t, x_in_r_f - sk_c, yr[0], yr[1], z_fwall - sk_h, z_fwall + 0.01);
    }
    // hook tab at the front edge
    box(-8, 8, y_in_f + 0.2, y_in_f + 1.5, z_fwall - 3.4, z_fwall + 0.01);
    hull() {
        box(-8, 8, y_in_f - 1.2, y_in_f + 0.2, z_fwall - 3.4, z_fwall - 2.6);
        box(-8, 8, y_in_f + 0.19, y_in_f + 0.2, z_fwall - 3.4, z_fwall - 1.6);
    }
}

/* ===================== REAR CAP ===================== */
module rear_cap() {
    difference() {
        intersection() {
            linear_extrude(z_top) footprint();
            union() {
                box(x_out_l-1, x_out_r+1, y_step, y_out_b+1, z_rwall, z_top);      // top
                box(x_out_l-1, x_out_r+1, y_step, y_rear, z_ftop - cap_press, z_top);   // front wall (presses the lid)
            }
        }
        for (c = [col_l, col_r]) translate([c[0], c[1], 0]) {
            translate([0, 0, z_col - 1]) cylinder(d = screw_d, h = 30);
            translate([0, 0, z_top - head_h]) cylinder(d = head_d, h = 5);
        }
    }
    // pads that sit on the screw columns
    difference() {
        union() {
            box(x_in_l + 0.15, col_l[0] + 3.3, col_l[1] - 3.3, col_l[1] + 3.3, z_col + 0.1, z_rwall + 0.01);
            box(col_r[0] - 3.3, x_in_r_b - 0.15, col_r[1] - 3.3, y_in_b - 0.15, z_col + 0.1, z_rwall + 0.01);
        }
        for (c = [col_l, col_r]) translate([c[0], c[1], z_col - 1]) cylinder(d = screw_d, h = 30);
    }
    // rib that keeps the RP2040 down in its cradle
    // v3: channel over the RP2040's top edge (bridge + a prong on each side)
    box(rp_x0 - 1.5, rp_x1 + 1.5, rp_y0 + 1, rp_y1 - 1, z_board + rp_wid + 0.2, z_rwall + 0.01);
    box(rp_x1 + 0.3, rp_x1 + 1.5, rp_y0 + 1, rp_y1 - 1, z_board + rp_wid - 2, z_rwall + 0.01);   // plug side
    box(rp_x0 - 1.5, rp_x0 - 0.3, rp_y0 + 1, rp_y0 + 10, z_board + rp_wid - 2, z_rwall + 0.01);  // component side, away from the USB end
}

/* ===================== PREVIEW ===================== */
module dummies() {
    color("black", 0.8) translate([bx0, by0, z_board]) cube([jb_wid, jb_len, jb_t]);
    color("dimgray") translate([0, 0, z_board + jb_t]) {
        translate([-8, -8, 0]) cube([16, 16, 13.23 - jb_t]);
        translate([0, 0, 12.91 - jb_t]) cylinder(d1 = cap_d, d2 = 20, h = 10);
        translate([0, 0, 12.91 - jb_t + 10]) cylinder(d = 20, h = 30.04 - 12.91 - 10);
    }
    color("royalblue", 0.8) translate([rp_x0, rp_y0, z_board]) cube([rp_t, rp_len, rp_wid]);
    color("silver") translate([rp_x0 - rp_usb_h, rp_y1 - 7, usb_cz - 4.45]) cube([rp_usb_h, 7.3, 8.9]);
}

module assembly() {
    color("orange") base();
    color("gold") front_lid();
    color("goldenrod", 0.85) rear_cap();
    dummies();
}

// print orientations
if (part == "base") base();
// lids print upside down: flipped by ROTATING 180 deg about x (a mirror would make a mirror-image part)
else if (part == "front_lid") translate([0, 0, z_ftop]) rotate([180, 0, 0]) front_lid();
else if (part == "rear_cap") translate([0, 0, z_top]) rotate([180, 0, 0]) rear_cap();
else if (part == "none") {}
else assembly();

echo(str("outer ", x_out_r - x_out_l, " x ", y_out_b - y_out_f, " mm; low section top ", z_ftop,
         " mm; tall section top ", z_top, " mm; board bottom ", z_board, " mm"));
