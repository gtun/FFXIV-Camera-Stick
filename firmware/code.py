import time
import struct
import board
import analogio
import digitalio
import usb_hid
import usb_cdc

DEADZONE = 0.08        # ignore the first 8% of travel (stops drift)
OUTER = 0.95           # 95% of travel counts as full

# Alt-mode keys (match FFXIV keybinds; Alt comes from your keyboard)
KEY_ZOOM_IN = 0x33     # ;  -> Zoom Camera In
KEY_ZOOM_OUT = 0x34    # '  -> Zoom Camera Out
KEY_TILT_UP = 0x36     # ,  -> Tilt Camera Up
KEY_TILT_DOWN = 0x37   # .  -> Tilt Camera Down
ZOOM_IN_DIRECTION = 1  # 1 = push right to zoom in; -1 = push left to zoom in
TILT_UP_DIRECTION = 1  # 1 = push up to tilt up; -1 = push down to tilt up
TAP_PERIOD = 0.15      # seconds per tap cycle (smaller = smoother, busier)
MIN_PRESS = 0.03       # shortest tap, so FFXIV always notices it

# Mouse mode (outside FFXIV)
MOUSE_SPEED = 900      # cursor speed for normal pushes, pixels per second
TIER_2 = 0.75          # push past this (0-1) for 2x speed
TIER_3 = 0.97          # push past this (0-1) for 3x speed
PRECISE_FACTOR = 0.125 # slowest speed (Left Ctrl + Alt): this fraction of MOUSE_SPEED, however far you push
CTRL_BLEND = 0.2       # Left Ctrl: this far (0-1) from the slowest speed toward the normal speed
LONG_PRESS = 0.5       # hold the stick in this long (seconds) without moving = right click
DRAG_START = 8         # pixels the cursor moves while pressed before it counts as a drag

gamepad = None
keyboard = None
mouse = None
for d in usb_hid.devices:
    if d.usage_page == 0x01 and d.usage == 0x05:
        gamepad = d
    elif d.usage_page == 0x01 and d.usage == 0x06:
        keyboard = d
    elif d.usage_page == 0x01 and d.usage == 0x02:
        mouse = d
if gamepad is None or keyboard is None or mouse is None:
    raise RuntimeError("Gamepad/keyboard/mouse not enabled - check boot.py, then unplug and replug")

link = usb_cdc.data  # second serial port, used by AutoHotkey
if link is not None:
    link.write_timeout = 0  # never wait on the PC to read replies

pin_v = analogio.AnalogIn(board.GP26)  # stick's VRx = up/down as you hold it
pin_h = analogio.AnalogIn(board.GP27)  # stick's VRy = left/right as you hold it
sw = digitalio.DigitalInOut(board.GP15)
sw.direction = digitalio.Direction.INPUT
sw.pull = digitalio.Pull.UP

def read(pin, samples=4):
    total = 0
    for _ in range(samples):
        total += pin.value
    return total // samples

def calibrate(pin):
    return sum(read(pin) for _ in range(20)) // 20

def scale(raw, center):
    if raw >= center:
        f = (raw - center) / (65535 - center)
    else:
        f = (raw - center) / center
    mag = abs(f)
    if mag < DEADZONE:
        return 0
    mag = min((mag - DEADZONE) / (OUTER - DEADZONE), 1.0)
    return int(mag * 127) if f > 0 else -int(mag * 127)

def pulse(value, phase, dt):
    """Tap pattern: longer presses the further the stick is pushed.
    Returns (key should be down now, updated phase)."""
    if value == 0:
        return False, 0.0
    duty = abs(value) / 127
    press = max(duty * TAP_PERIOD, MIN_PRESS)
    phase = (phase + dt) % TAP_PERIOD
    return phase < press, phase

time.sleep(0.2)                 # let the stick settle
center_v = calibrate(pin_v)     # center is measured at startup,
center_h = calibrate(pin_h)     # so don't touch the stick while it boots
print("Centers:", center_v, center_h)

# Modes: R = camera (right stick), L = walk (left stick), Z = zoom/tilt keys
# Outside FFXIV: M = mouse, P = slower (Left Ctrl), S = slowest (Left Ctrl + Alt)
# J = stream: the board only reports the stick position on the command port
#     ("J<h>,<v>" lines) and AutoHotkey turns it into arrow keys or scrolling
MODES = {"R": b"camera\r\n", "L": b"walk\r\n", "Z": b"zoom/tilt\r\n",
         "M": b"mouse\r\n", "P": b"mouse slower\r\n", "S": b"mouse slowest\r\n",
         "J": b"stream\r\n"}
MOUSE_MODES = "MPS"
mouse_x = 0.0         # fractional pixels carried between loops
mouse_y = 0.0
mouse_btn = 0         # mouse button the board is holding down (1 = left, 2 = right)
click = "idle"        # idle / pending / drag / done
press_t = 0.0
press_moved = 0
last_stream = None    # last stick position sent in stream mode
last_stream_t = 0.0

def mouse_report(btn, dx=0, dy=0):
    global mouse_btn
    try:
        mouse.send_report(struct.pack("<Bbbb", btn, dx, dy, 0))
        mouse_btn = btn
        return True
    except OSError:
        return False
mode = "R"
last_pad = None
last_keys = None
zoom_phase = 0.0
tilt_phase = 0.0
last_time = time.monotonic()

while True:
    now = time.monotonic()
    dt = now - last_time
    last_time = now

    # Commands from AutoHotkey
    if link is not None and link.in_waiting:
        for ch in link.read(link.in_waiting):
            c = chr(ch).upper()
            if c in MODES:
                mode = c
                last_stream = None    # send the position right away
                link.write(MODES[c])

    h = -scale(read(pin_h), center_h)  # left/right reads backwards, so flip it
    v = scale(read(pin_v), center_v)   # up = negative, down = positive
    buttons = 0 if sw.value else 1     # button 1 = stick pressed in

    in_mouse = mode in MOUSE_MODES

    # Gamepad
    if in_mouse or mode == "J":  # mouse/stream: no gamepad input at all
        pad = struct.pack("<Hbbbb", 0, 0, 0, 0, 0)
    elif mode == "L":  # walk: left stick
        pad = struct.pack("<Hbbbb", buttons, h, v, 0, 0)
    elif mode == "Z":  # zoom/tilt uses keys, so the sticks stay centered
        pad = struct.pack("<Hbbbb", buttons, 0, 0, 0, 0)
    else:              # camera: right stick
        pad = struct.pack("<Hbbbb", buttons, 0, 0, h, v)

    if pad != last_pad:
        try:
            gamepad.send_report(pad)
            last_pad = pad
        except OSError:
            pass  # USB not ready yet; try again next loop

    # Stream mode: report the stick position (on change, and every 0.1 s
    # so AutoHotkey knows the board is still there)
    if mode == "J" and link is not None:
        stick = (h, v)
        if (stick != last_stream and now - last_stream_t >= 0.01) or now - last_stream_t >= 0.1:
            try:
                link.write(("J%d,%d\n" % stick).encode())
            except OSError:
                pass
            last_stream = stick
            last_stream_t = now

    # Keys (Alt mode only): left/right = zoom, up/down = tilt
    keys = []
    if mode == "Z":
        on, zoom_phase = pulse(h, zoom_phase, dt)
        if on:
            keys.append(KEY_ZOOM_IN if h * ZOOM_IN_DIRECTION > 0 else KEY_ZOOM_OUT)
        on, tilt_phase = pulse(v, tilt_phase, dt)
        if on:
            keys.append(KEY_TILT_UP if v * TILT_UP_DIRECTION < 0 else KEY_TILT_DOWN)
    else:
        zoom_phase = 0.0
        tilt_phase = 0.0

    key_report = bytes([0, 0] + keys + [0] * (6 - len(keys)))
    if key_report != last_keys:
        try:
            keyboard.send_report(key_report)
            last_keys = key_report
        except OSError:
            pass

    # Mouse (outside FFXIV): stick moves the cursor
    dx = dy = 0
    if in_mouse and (h or v):
        slowest = MOUSE_SPEED * PRECISE_FACTOR
        mag = (h * h + v * v) ** 0.5 / 127        # 0 at the deadzone edge, 1 at full push
        if mag >= TIER_3:
            speed = MOUSE_SPEED * 3
        elif mag >= TIER_2:
            speed = MOUSE_SPEED * 2
        else:
            speed = MOUSE_SPEED
        if mode == "S":                           # Left Ctrl + Alt: one slowest speed
            speed = slowest
        elif mode == "P":                         # Left Ctrl: 20% of the way from slowest to normal
            speed = slowest + CTRL_BLEND * (speed - slowest)
        norm = (h * h + v * v) ** 0.5
        mouse_x += speed * dt * h / norm
        mouse_y += speed * dt * v / norm
        dx = max(-127, min(127, int(mouse_x)))
        dy = max(-127, min(127, int(mouse_y)))
        mouse_x -= dx
        mouse_y -= dy
    elif not in_mouse:
        mouse_x = mouse_y = 0.0

    # Clicks: quick press = left click, press and hold still = right click,
    # press and move = left-button drag
    pressed = in_mouse and not sw.value
    if click == "idle":
        if pressed:
            click, press_t, press_moved = "pending", now, 0
    elif click == "pending":
        press_moved += abs(dx) + abs(dy)
        if not pressed:                           # quick press: left click
            mouse_report(1); mouse_report(0)
            click = "idle"
        elif press_moved >= DRAG_START:           # moving while pressed: drag
            mouse_report(1)
            click = "drag"
        elif now - press_t >= LONG_PRESS:         # held still: right click
            mouse_report(2); mouse_report(0)
            click = "done"
    elif not pressed:                             # drag or done: wait for release
        if mouse_btn:
            mouse_report(0)
        click = "idle"

    if dx or dy:
        mouse_report(mouse_btn, dx, dy)

    time.sleep(0.005)
