// Connect IQ Store (.iq) build: no bundled Thailand basemap, landcover, or contours (~4.6 MB saved).
// Uses the watch's built-in Garmin TopoActive map (GARMIN MAP / MapTrackView) as the primary MAP page.
import Toybox.Lang;

const BM_ON = false;
const BM_LAT0 = 4.0;
const BM_LON0 = 96.0;
const BM_CELL = 2;

function bmIds() as Dictionary {
    return {};
}

const LC_CELL = 1;
const LC_N = 120;
const LC_M = 2;
const LC_C = 6;
const LC_ON = false;

function lcIds() as Dictionary {
    return {};
}

const CE_CELL = 1;

function ceIds() as Dictionary {
    return {};
}
