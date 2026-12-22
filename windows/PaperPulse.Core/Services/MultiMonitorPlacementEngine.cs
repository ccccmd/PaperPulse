using System;
using System.Collections.Generic;
using System.Linq;
using PaperPulse.Core.Models;

namespace PaperPulse.Core.Services
{
    public readonly struct ScreenRect2D : IEquatable<ScreenRect2D>
    {
        public double X { get; }
        public double Y { get; }
        public double Width { get; }
        public double Height { get; }

        public ScreenRect2D(double x, double y, double width, double height)
        {
            X = x;
            Y = y;
            Width = Math.Max(0, width);
            Height = Math.Max(0, height);
        }

        public double Left => X;
        public double Top => Y;
        public double Right => X + Width;
        public double Bottom => Y + Height;
        public double MidX => X + Width * 0.5;
        public double MidY => Y + Height * 0.5;
        public double Area => Width * Height;

        public ScreenRect2D Intersect(ScreenRect2D other)
        {
            var x1 = Math.Max(Left, other.Left);
            var y1 = Math.Max(Top, other.Top);
            var x2 = Math.Min(Right, other.Right);
            var y2 = Math.Min(Bottom, other.Bottom);
            return (x2 > x1 && y2 > y1)
                ? new ScreenRect2D(x1, y1, x2 - x1, y2 - y1)
                : new ScreenRect2D(0, 0, 0, 0);
        }

        public bool Equals(ScreenRect2D other) =>
            Math.Abs(X - other.X) < 0.01 &&
            Math.Abs(Y - other.Y) < 0.01 &&
            Math.Abs(Width - other.Width) < 0.01 &&
            Math.Abs(Height - other.Height) < 0.01;

        public override bool Equals(object? obj) => obj is ScreenRect2D other && Equals(other);
        public override int GetHashCode() => HashCode.Combine(Math.Round(X, 1), Math.Round(Y, 1), Math.Round(Width, 1), Math.Round(Height, 1));
    }

    public sealed class MonitorBoundsSnapshot
    {
        public string Id { get; init; } = string.Empty;
        public ScreenRect2D FullFrame { get; init; }
        public ScreenRect2D WorkArea { get; init; }
        public bool IsPrimary { get; init; }
    }

    public sealed class SummonDecision
    {
        public bool ShouldHide { get; init; }
        public string TargetScreenId { get; init; } = string.Empty;
        public bool ShouldRelocate { get; init; }
        public bool ShouldRaiseAboveWindows { get; init; }
    }

    public static class MultiMonitorPlacementEngine
    {
        public static double SquaredDistance(double px, double py, ScreenRect2D rect)
        {
            var dx = Math.Max(0, Math.Max(rect.Left - px, px - rect.Right));
            var dy = Math.Max(0, Math.Max(rect.Top - py, py - rect.Bottom));
            return dx * dx + dy * dy;
        }

        public static MonitorBoundsSnapshot? ResolveScreenForPoint(
            double px,
            double py,
            IReadOnlyList<MonitorBoundsSnapshot> screens)
        {
            if (screens.Count == 0) return null;

            MonitorBoundsSnapshot? best = null;
            var bestDist = double.MaxValue;

            foreach (var screen in screens)
            {
                var d = SquaredDistance(px, py, screen.FullFrame);
                if (d < bestDist - 0.001)
                {
                    bestDist = d;
                    best = screen;
                }
                else if (Math.Abs(d - bestDist) <= 0.001 && best != null)
                {
                    // Windows 任务栏托盘位于屏幕底部，上下双屏边界点击优先匹配底边贴近该点的显示器
                    var curBottomDiff = Math.Abs(py - best.FullFrame.Bottom);
                    var candBottomDiff = Math.Abs(py - screen.FullFrame.Bottom);
                    if (candBottomDiff < curBottomDiff)
                    {
                        best = screen;
                    }
                }
            }
            return best;
        }

        /// <summary>
        /// Computes the exact DIP screen rectangle of the visible frosted-glass island inside the 700x700 transparent WPF canvas.
        /// </summary>
        public static ScreenRect2D VisibleMainIslandRectWpf(
            double windowLeft,
            double windowTop,
            double canvasWidth,
            double canvasHeight,
            double horizontalPad,
            double verticalPad,
            double islandWidth,
            double islandHeight,
            bool flipDetailToLeft,
            bool isEdgeTucked)
        {
            if (isEdgeTucked)
            {
                const double handleW = 18.0;
                const double handleH = 132.0;
                var left = flipDetailToLeft
                    ? (windowLeft + canvasWidth - horizontalPad - handleW)
                    : (windowLeft + horizontalPad);
                var top = windowTop + (canvasHeight - handleH) * 0.5;
                return new ScreenRect2D(left, top, handleW, handleH);
            }

            var sbLeft = flipDetailToLeft
                ? (windowLeft + canvasWidth - horizontalPad - islandWidth)
                : (windowLeft + horizontalPad);
            return new ScreenRect2D(sbLeft, windowTop + verticalPad, islandWidth, islandHeight);
        }

        public static MonitorBoundsSnapshot? ResolveScreenForVisibleIsland(
            ScreenRect2D islandRect,
            IReadOnlyList<MonitorBoundsSnapshot> screens)
        {
            if (screens.Count == 0) return null;

            MonitorBoundsSnapshot? bestOverlap = null;
            var bestArea = 0.0;

            foreach (var s in screens)
            {
                var area = islandRect.Intersect(s.WorkArea).Area;
                if (area > bestArea)
                {
                    bestArea = area;
                    bestOverlap = s;
                }
            }

            if (bestOverlap != null) return bestOverlap;

            return screens
                .OrderBy(s => SquaredDistance(islandRect.MidX, islandRect.MidY, s.WorkArea))
                .FirstOrDefault();
        }

        public static bool IsIslandClearlyVisible(
            ScreenRect2D islandRect,
            MonitorBoundsSnapshot targetScreen,
            double minimumFraction = 0.82)
        {
            var total = Math.Max(1.0, islandRect.Area);
            var inter = islandRect.Intersect(targetScreen.WorkArea).Area;
            return (inter / total) >= minimumFraction;
        }

        public static SummonDecision DecideSummonOrHide(
            bool isWindowVisible,
            bool isEdgeTucked,
            WindowPinMode pinMode,
            bool isTemporarilyRaisedAboveWindows,
            ScreenRect2D currentIslandRect,
            MonitorBoundsSnapshot targetScreen)
        {
            var clearlyOnTarget = IsIslandClearlyVisible(currentIslandRect, targetScreen);
            var needsRaiseForDesktopPin = (pinMode == WindowPinMode.DesktopPinned && !isTemporarilyRaisedAboveWindows);

            if (!isWindowVisible || isEdgeTucked || !clearlyOnTarget || needsRaiseForDesktopPin)
            {
                return new SummonDecision
                {
                    ShouldHide = false,
                    TargetScreenId = targetScreen.Id,
                    ShouldRelocate = !clearlyOnTarget || isEdgeTucked,
                    ShouldRaiseAboveWindows = pinMode == WindowPinMode.DesktopPinned
                };
            }

            return new SummonDecision
            {
                ShouldHide = true,
                TargetScreenId = targetScreen.Id,
                ShouldRelocate = false,
                ShouldRaiseAboveWindows = false
            };
        }

        public static (double Left, double Top, bool FlipDetailToLeft) ComputeSafeWindowOriginWpf(
            double currentLeft,
            double currentTop,
            MonitorBoundsSnapshot? previousScreen,
            MonitorBoundsSnapshot targetScreen,
            double canvasWidth,
            double canvasHeight,
            double horizontalPad,
            double verticalPad,
            double dockedEdgeGap,
            double islandWidth,
            double islandHeight,
            bool hasOpenDetailCard,
            double detailCardTotalSpan,
            EdgeDockSide edgeDockSide,
            bool currentFlipDetailToLeft)
        {
            var work = targetScreen.WorkArea;
            var flip = currentFlipDetailToLeft;

            // 1. Safe vertical placement (prioritizes keeping top header bar >= work.Top + gap even on 768p laptops!)
            var candidateTop = double.IsNaN(currentTop) || double.IsInfinity(currentTop)
                ? (work.Top + 24.0)
                : currentTop;

            if (previousScreen != null && previousScreen.Id != targetScreen.Id && previousScreen.WorkArea.Height > 100)
            {
                var prevIslandTop = candidateTop + verticalPad;
                var ratioY = Math.Clamp((prevIslandTop - previousScreen.WorkArea.Top) / previousScreen.WorkArea.Height, 0.02, 0.45);
                candidateTop = work.Top + ratioY * work.Height - verticalPad;
            }

            var minWinTop = work.Top + dockedEdgeGap - verticalPad;
            var maxWinTop = work.Bottom - dockedEdgeGap - islandHeight - verticalPad;
            var targetTop = maxWinTop < minWinTop
                ? minWinTop
                : Math.Max(minWinTop, Math.Min(candidateTop, maxWinTop));

            // 2. Horizontal placement (docked vs free-floating)
            if (edgeDockSide == EdgeDockSide.Left)
            {
                return (work.Left + dockedEdgeGap - horizontalPad, targetTop, false);
            }
            if (edgeDockSide == EdgeDockSide.Right)
            {
                return (work.Right - dockedEdgeGap - (canvasWidth - horizontalPad), targetTop, true);
            }

            var safeCurLeft = double.IsNaN(currentLeft) || double.IsInfinity(currentLeft)
                ? (work.Right - canvasWidth - 8.0)
                : currentLeft;
            var currentIsland = VisibleMainIslandRectWpf(
                safeCurLeft,
                targetTop,
                canvasWidth,
                canvasHeight,
                horizontalPad,
                verticalPad,
                islandWidth,
                islandHeight,
                flip,
                isEdgeTucked: false);

            double candidateIslandLeft;
            if (previousScreen != null && previousScreen.Id != targetScreen.Id && previousScreen.WorkArea.Width > islandWidth)
            {
                var availPrev = Math.Max(1.0, previousScreen.WorkArea.Width - islandWidth);
                var availTarget = Math.Max(0.0, work.Width - islandWidth - 2 * dockedEdgeGap);
                var ratioX = Math.Clamp((currentIsland.Left - previousScreen.WorkArea.Left) / availPrev, 0.0, 1.0);
                candidateIslandLeft = work.Left + dockedEdgeGap + ratioX * availTarget;
            }
            else if (IsIslandClearlyVisible(currentIsland, targetScreen, 0.98))
            {
                candidateIslandLeft = currentIsland.Left;
            }
            else
            {
                candidateIslandLeft = flip
                    ? (work.Right - islandWidth - 18.0)
                    : (work.Left + 18.0);
            }

            var maxIslandLeft = Math.Max(work.Left + dockedEdgeGap, work.Right - dockedEdgeGap - islandWidth);
            candidateIslandLeft = Math.Max(work.Left + dockedEdgeGap, Math.Min(candidateIslandLeft, maxIslandLeft));

            var islandCenter = candidateIslandLeft + islandWidth * 0.5;
            if (Math.Abs(islandCenter - work.MidX) > 36.0)
            {
                flip = islandCenter > work.MidX;
            }

            if (hasOpenDetailCard && work.Width >= (islandWidth + detailCardTotalSpan + 2 * dockedEdgeGap))
            {
                if (flip)
                {
                    var detailLeft = candidateIslandLeft - detailCardTotalSpan;
                    if (detailLeft < work.Left + dockedEdgeGap)
                    {
                        candidateIslandLeft += (work.Left + dockedEdgeGap - detailLeft);
                    }
                }
                else
                {
                    var detailRight = candidateIslandLeft + islandWidth + detailCardTotalSpan;
                    if (detailRight > work.Right - dockedEdgeGap)
                    {
                        candidateIslandLeft -= (detailRight - (work.Right - dockedEdgeGap));
                    }
                }
            }

            var finalWinLeft = flip
                ? (candidateIslandLeft + islandWidth + horizontalPad - canvasWidth)
                : (candidateIslandLeft - horizontalPad);

            return (finalWinLeft, targetTop, flip);
        }

        /// <summary>
        /// Bounded multi-monitor seam check: prevents cursor movement on an adjacent monitor from falsely untucking or oscillating a docked edge handle.
        /// </summary>
        public static (bool ShouldAnticipate, bool ShouldUntuck) EvaluateTuckedEdgeCursorZone(
            double cursorX,
            double cursorY,
            ScreenRect2D workArea,
            EdgeDockSide side,
            bool flipDetailToLeft,
            double handleTop,
            double handleBottom)
        {
            if (cursorY < handleTop - 16.0 || cursorY > handleBottom + 16.0)
            {
                return (false, false);
            }

            var withinHandleY = cursorY >= handleTop - 10.0 && cursorY <= handleBottom + 10.0;
            var isRight = (side == EdgeDockSide.Right) || (side == EdgeDockSide.None && flipDetailToLeft);

            if (isRight)
            {
                var inwardDist = workArea.Right - cursorX;
                var anticipate = inwardDist >= -8.0 && inwardDist <= 44.0;
                var untuck = withinHandleY && inwardDist >= -4.0 && inwardDist <= 10.0;
                return (anticipate, untuck);
            }
            else
            {
                var inwardDist = cursorX - workArea.Left;
                var anticipate = inwardDist >= -8.0 && inwardDist <= 44.0;
                var untuck = withinHandleY && inwardDist >= -4.0 && inwardDist <= 10.0;
                return (anticipate, untuck);
            }
        }
    }
}
