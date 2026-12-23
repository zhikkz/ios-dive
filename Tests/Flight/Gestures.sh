#!/bin/bash
# How a tap, a scroll, a page turn and a pinch are planned and timed, in the device library itself.
# No phone, pairing or network. Needs the crates cached, as Tools/prepare.sh leaves them.
set -euo pipefail
cd "$(dirname "$0")/../.."
export CARGO_TARGET_DIR="${CARGO_TARGET_DIR:-$PWD/build/GestureChecks}"
log=$(mktemp "${TMPDIR:-/tmp}/flight-gestures.XXXXXXXX")
trap 'rm "$log"' EXIT
tests=(
    a_tap_and_a_drag_are_what_a_finger_does
    a_tap_is_held_from_when_it_went_down
    vertical_scroll_lands_at_rest
    a_scroll_takes_no_longer_than_it_did
    a_page_turn_keeps_its_speed_to_the_lift
    a_pinch_spreads_two_fingers_about_its_centre
    a_pinch_turns_clockwise_by_its_degrees
    a_late_pinch_still_puts_down_and_lifts_both_fingers
    a_gesture_keeps_to_its_timetable_while_reports_take_time
    a_gesture_running_very_late_leaves_out_only_the_middle_of_a_movement
    every_change_of_fingers_is_sent
    a_touch_told_to_stop_lifts_only_what_is_down
    fingers_cut_off_are_all_lifted_at_once
    an_input_gets_the_time_its_length_needs
    an_input_is_sent_again_only_when_none_of_it_went
)
cd iOS/Vendor/RoamRun/RoamRunDevice
cargo test --offline --locked --lib -- --exact "${tests[@]/#/tests::}" | tee "$log"
# A renamed test would otherwise be left out without a word.
grep -q "^test result: ok. ${#tests[@]} passed" "$log" || { echo "Expected ${#tests[@]} gesture tests to run." >&2; exit 1; }
