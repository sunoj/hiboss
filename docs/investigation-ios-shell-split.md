KB consulted: “A navigation stack in a side column inherits the far edge's safe area.”

# iOS split-view geometry

The folded Duo simulator has a 466-point window and a trailing system rail. The demo width override
exercises the two-column layout inside that window. The unfolded landscape target is 951 points
wide. Measurements from the folded preview describe that preview only.

On the folded simulator the adaptive SwiftUI split selected the requested Today row. With a regular
horizontal size class the row's right edge was 188.3 points and the detail button's left edge was
32 points. The recording shows the sidebar overlaying a dimmed detail. On the iPad mini, a compact
navigation stack preserved the Sessions back button when the same selection moved to portrait.

UIKit exposes both the requested split behavior and the behavior it actually adopted. The probe
checks the effective display mode, column frames and hit testing in a tab containing a native
double-column split view. [Apple's split-behavior reference](https://developer.apple.com/documentation/uikit/uisplitviewcontroller/preferredsplitbehavior)

## Folded simulator measurements

The probe ran on a 466-point iPhone Duo simulator under iOS 27.2. Its tab bar controller held a
double-column split with one view controller and one standard button per column. Every case
requested tiled behavior and the one-beside-secondary mode. At the window's vertical midpoint,
the probe hit-tested one point per horizontal point and counted hits within each column.

| Horizontal trait | Width settings | Collapsed | List hits | Detail hits |
| --- | --- | --- | ---: | ---: |
| Inherited | Automatic | Yes | 0 | 466 |
| Inherited | Explicit | Yes | 0 | 466 |
| Regular | Automatic | No | 0 | 466 |
| Regular | Explicit | No | 183 | 277 |

Explicit widths used a 100-point minimum for each column and a 186-point preferred and maximum
primary width. The last configuration showed two visible, interactive columns and the system tab
rail. The detail controller's raw view bounds still covered the window, so the nominal mode and
raw controller frames alone cannot establish that both columns are usable.

The probe uses public UIKit APIs. The secondary minimum-width property requires iOS 26 or later.

## HiBoss verification

Setting a 100-point secondary minimum on the SwiftUI detail column let the same system split tile
the Today list beside the decision card. On the folded Duo preview, the card for a newly selected
row opened to the right of that row and the row remained selected. The UI test records the
screenshot and compares the right edge of the row with the left edge of the decision button.
The app continues to use one column on the folded display with normal settings.
