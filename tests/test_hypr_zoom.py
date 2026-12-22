"""Offline tests. Never call the running compositor."""
from pathlib import Path
import runpy
import unittest
from unittest.mock import Mock, patch

z = runpy.run_path(str(Path(__file__).resolve().parents[1] / "bin/hypr-zoom"))
plan, bounds = z["plan"], z["bounds"]


def monitor(name, w, h, x, y):
    return dict(name=name, description=name + " model", x=x, y=y, width=w,
                height=h, scale=1, transform=0, refreshRate=60, id=1)


class Zoom(unittest.TestCase):
    def setUp(self):
        self.live = dict(top=monitor("top", 2560, 1440, 640, 0),
                         main=monitor("main", 3840, 2160, 0, 1440),
                         lower=monitor("lower", 1920, 1080, 960, 3600))
        self.cfg = z["rules"]("""
            monitor=desc:top model,preferred,640x0,1,transform,2
            monitor=main,preferred,0x1440,1
            monitor=desc:lower model,preferred,960x3600,1
            monitor=,preferred,auto,1
        """)

    def test_limits_and_round_trips(self):
        live = self.live
        for action in ["out"] * 15 + ["in"] * 25 + ["out"] * 20 + ["reset"]:
            new = plan(live, self.cfg, action)
            top, main, low = map(bounds, new.values())
            self.assertEqual(top[3], main[1])
            self.assertEqual(main[3], low[1])
            self.assertEqual(len({l+r for l,t,r,b in [top,main,low]}), 1)
            self.assertEqual(new["top"]["transform"], 2)
            if new != live and live is not self.live and action != "reset":
                reverse = "in" if action == "out" else "out"
                self.assertEqual(plan(new, self.cfg, reverse), live)
            live = new
        self.assertEqual(bounds(live["lower"]), (960,3600,2880,4680))

    def test_stale_geometry(self):
        live = {n:dict(m, scale=.8) for n,m in self.live.items()}
        fixed = plan(plan(live, self.cfg, "in"), self.cfg, "out")
        self.assertEqual(bounds(fixed["main"]), (0,1800,4800,4500))

    def test_rotated_side_screen_and_virtual(self):
        self.live["left"] = monitor("left", 1920, 1080, -1080, 1440)
        self.live["virtual"] = monitor("virtual", 800, 600, 20000, 20000)
        self.cfg.update(z["rules"]("monitor=left,preferred,-1080x1440,1,transform,1"))
        new = plan(self.live, self.cfg, "out")
        self.assertNotIn("virtual", new)
        self.assertEqual(bounds(new["left"])[2], new["main"]["x"])

    def test_collision_rejected(self):
        self.cfg["main"][2] = "0x100"
        with self.assertRaises(ValueError):
            plan(self.live, self.cfg, "in")

    def test_rollback(self):
        apply = Mock(side_effect=[RuntimeError("partial batch"), None])
        zoom = z["zoom"]
        with patch.dict(zoom.__globals__, monitors=lambda:self.live, floats=lambda:{},
                        rules=lambda _:self.cfg, apply=apply, ctl=Mock()), patch.object(Path,"exists",return_value=True), patch.object(Path,"read_text",return_value=""):
            with self.assertRaises(RuntimeError):
                zoom("in")
        apply.assert_called_with(self.live)

    def test_only_newly_lost_groups(self):
        old = dict(at=[1000,3700], size=[700,900], workspace=4, monitor=1,
                   focusHistoryID=1, grouped=["a","b"])
        lost = dict(old, at=[3000,7355])
        current = dict(a=lost,b=lost,c=dict(old,at=[1000,4679]),d=lost)
        ctl = Mock()
        recover = z["recover"]
        with patch.dict(recover.__globals__, floats=lambda:current, ctl=ctl):
            recover(dict(a=old,b=old,c=old,d=lost), self.live, {"lower":self.live["lower"]})
        ctl.assert_called_once_with("dispatch","movewindowpixel","exact 1000 3700,address:a")


if __name__ == "__main__":
    unittest.main()
