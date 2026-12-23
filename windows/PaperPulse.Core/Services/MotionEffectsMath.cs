using System;
using System.Collections.Generic;

namespace PaperPulse.Core.Services
{
    public sealed class CelebrationParticleSeed
    {
        public int Index { get; init; }
        public double OriginXNorm { get; init; }
        public double OriginYNorm { get; init; }
        public double VelocityX { get; init; }
        public double VelocityY { get; init; }
        public double Gravity { get; init; }
        public double Drag { get; init; }
        public double SpinSpeed { get; init; }
        public double FlutterSpeed { get; init; }
        public double InitialPhase { get; init; }
        public double Width { get; init; }
        public double Height { get; init; }
        public int ColorKind { get; init; } // 0: Emerald, 1: CCF-A Gold, 2: Cyan Spark, 3: Warm Pearl
        public bool IsSparkCircle { get; init; }
    }

    public readonly struct CelebrationParticleFrame
    {
        public double X { get; init; }
        public double Y { get; init; }
        public double RotationDegrees { get; init; }
        public double TumbleScaleX { get; init; }
        public double Opacity { get; init; }
    }

    public static class MotionEffectsMath
    {
        public const double CelebrationDuration = 1.48;
        public const double IgnitionSweepDuration = 0.82;

        public static double Clamp01(double value) =>
            Math.Min(1.0, Math.Max(0.0, value));

        /// <summary>
        /// Ease-Out-Quint: 1 - (1 - t)^5 (smooth, zero-bounce deceleration)
        /// </summary>
        public static double EaseOutQuint(double t)
        {
            var c = Clamp01(t);
            var inv = 1.0 - c;
            return 1.0 - (inv * inv * inv * inv * inv);
        }

        /// <summary>
        /// Ease-Out-Expo: snappy instrument odometer & laser draw curve
        /// </summary>
        public static double EaseOutExpo(double t)
        {
            var c = Clamp01(t);
            return c >= 1.0 ? 1.0 : 1.0 - Math.Pow(2.0, -10.0 * c);
        }

        /// <summary>
        /// Exact point on horizontal-tangent Cubic Bezier segment between (p0X, p0Y) and (p1X, p1Y), keeping the laser spark 100% locked onto the curve.
        /// </summary>
        public static (double X, double Y) HorizontalTangentBezierPoint(
            double p0X,
            double p0Y,
            double p1X,
            double p1Y,
            double t)
        {
            var u = Clamp01(t);
            var inv = 1.0 - u;
            var midX = (p0X + p1X) * 0.5;
            var inv2 = inv * inv;
            var inv3 = inv2 * inv;
            var u2 = u * u;
            var u3 = u2 * u;

            var x = inv3 * p0X + 3.0 * inv2 * u * midX + 3.0 * inv * u2 * midX + u3 * p1X;
            var y = inv3 * p0Y + 3.0 * inv2 * u * p0Y + 3.0 * inv * u2 * p1Y + u3 * p1Y;
            return (x, y);
        }

        public static (double X, double Y) SparklineBezierPoint(
            IReadOnlyList<(double X, double Y)> points,
            double progress)
        {
            if (points.Count == 0) return (0, 0);
            if (points.Count == 1) return points[0];
            var p = Clamp01(progress);
            var scaled = (points.Count - 1) * p;
            var seg = Math.Clamp((int)Math.Floor(scaled), 0, points.Count - 2);
            var localT = scaled - seg;
            var a = points[seg];
            var b = points[seg + 1];
            return HorizontalTangentBezierPoint(a.X, a.Y, b.X, b.Y, localT);
        }

        /// <summary>
        /// Normalized clinical-cybernetic ECG P-Q-R-S-T waveform in [-1.0, 1.0] (negative = upward spike)
        /// </summary>
        public static double EcgNormalizedY(double xNorm)
        {
            var x = Clamp01(xNorm);
            var pWave = -0.18 * Math.Exp(-Math.Pow((x - 0.22) / 0.045, 2.0));
            var qDip = 0.22 * Math.Exp(-Math.Pow((x - 0.36) / 0.018, 2.0));
            var rPeak = -0.96 * Math.Exp(-Math.Pow((x - 0.43) / 0.024, 2.0));
            var sDip = 0.48 * Math.Exp(-Math.Pow((x - 0.50) / 0.022, 2.0));
            var tWave = -0.28 * Math.Exp(-Math.Pow((x - 0.70) / 0.058, 2.0));
            return Math.Clamp(pWave + qDip + rPeak + sDip + tWave, -1.0, 1.0);
        }

        /// <summary>
        /// Oscilloscope phosphor afterglow intensity [0.0 .. 1.0] behind traveling headPhase
        /// </summary>
        public static double EcgPhosphorIntensity(double sampleX, double headPhase, double tailLength = 0.42)
        {
            var s = Clamp01(sampleX);
            var h = headPhase - Math.Floor(headPhase);
            var distBehind = h - s;
            if (distBehind < 0) distBehind += 1.0;
            if (distBehind > tailLength) return 0.0;
            var norm = 1.0 - (distBehind / Math.Max(0.01, tailLength));
            return norm * norm;
        }

        public static double EcgCycleDuration(bool isSprinting, bool hasUrgentDeadline)
        {
            if (isSprinting) return 1.12;
            if (hasUrgentDeadline) return 1.65;
            return 2.60;
        }

        public static List<CelebrationParticleSeed> GenerateCelebrationSeeds(int count = 38, int burstToken = 1)
        {
            var total = Math.Max(8, count);
            var state = 0x5050554C53452026UL ^ ((ulong)burstToken * 0x9E3779B97F4A7C15UL);

            double NextUnit()
            {
                state = unchecked(state * 6364136223846793005UL + 1442695040888963407UL);
                return ((state >> 16) & 0xFFFFUL) / 65535.0;
            }

            var seeds = new List<CelebrationParticleSeed>(total);
            for (var i = 0; i < total; i++)
            {
                var originX = 0.22 + NextUnit() * 0.56;
                var originY = 0.30 + NextUnit() * 0.18;
                var spreadAngle = (-Math.PI * 0.5) + (NextUnit() - 0.5) * (Math.PI * 0.78);
                var speed = 135.0 + NextUnit() * 195.0;
                var vx = Math.Cos(spreadAngle) * speed;
                var vy = Math.Sin(spreadAngle) * speed - 35.0;
                var gravity = 280.0 + NextUnit() * 110.0;
                var drag = 1.45 + NextUnit() * 0.85;
                var spin = (NextUnit() - 0.5) * 9.5;
                var flutter = 6.0 + NextUnit() * 8.5;
                var phase = NextUnit() * Math.PI * 2.0;
                var isCircle = (i % 4 == 0);
                var w = isCircle ? (3.6 + NextUnit() * 2.4) : (6.0 + NextUnit() * 3.6);
                var h = isCircle ? w : (3.0 + NextUnit() * 2.0);

                var colorKind = (i % 7) switch
                {
                    0 or 2 or 5 => 0, // Emerald
                    1 or 4 => 1,      // CCF-A Gold
                    3 => 2,           // Cyan Spark
                    _ => 3            // Warm Pearl
                };

                seeds.Add(new CelebrationParticleSeed
                {
                    Index = i,
                    OriginXNorm = originX,
                    OriginYNorm = originY,
                    VelocityX = vx,
                    VelocityY = vy,
                    Gravity = gravity,
                    Drag = drag,
                    SpinSpeed = spin,
                    FlutterSpeed = flutter,
                    InitialPhase = phase,
                    Width = w,
                    Height = h,
                    ColorKind = colorKind,
                    IsSparkCircle = isCircle
                });
            }
            return seeds;
        }

        public static bool TryEvaluateParticle(
            CelebrationParticleSeed seed,
            double elapsed,
            double canvasWidth,
            double canvasHeight,
            out CelebrationParticleFrame frame)
        {
            if (elapsed < 0 || elapsed > CelebrationDuration)
            {
                frame = default;
                return false;
            }

            var progress = elapsed / CelebrationDuration;
            var dragFactor = (1.0 - Math.Exp(-seed.Drag * elapsed)) / seed.Drag;
            var startX = seed.OriginXNorm * canvasWidth;
            var startY = seed.OriginYNorm * canvasHeight;

            var x = startX + seed.VelocityX * dragFactor + Math.Sin(elapsed * 3.4 + seed.InitialPhase) * 6.5;
            var y = startY + seed.VelocityY * dragFactor + 0.5 * seed.Gravity * elapsed * elapsed;

            var rotDeg = (seed.InitialPhase + seed.SpinSpeed * elapsed) * (180.0 / Math.PI);
            var tumble = Math.Max(0.22, Math.Abs(Math.Cos(seed.FlutterSpeed * elapsed + seed.InitialPhase)));

            var fadeIn = Math.Min(1.0, progress / 0.07);
            var fadeOut = progress < 0.58 ? 1.0 : Math.Max(0.0, 1.0 - ((progress - 0.58) / 0.42));
            var opacity = fadeIn * (fadeOut * fadeOut);

            frame = new CelebrationParticleFrame
            {
                X = x,
                Y = y,
                RotationDegrees = rotDeg,
                TumbleScaleX = seed.IsSparkCircle ? 1.0 : tumble,
                Opacity = opacity
            };
            return true;
        }
    }

    public readonly struct DetailChoreographyDecision : IEquatable<DetailChoreographyDecision>
    {
        public bool ShouldPlayFullCardEntrance { get; init; }
        public bool ShouldGlideChartInPlace { get; init; }

        public bool Equals(DetailChoreographyDecision other) =>
            ShouldPlayFullCardEntrance == other.ShouldPlayFullCardEntrance &&
            ShouldGlideChartInPlace == other.ShouldGlideChartInPlace;

        public override bool Equals(object? obj) =>
            obj is DetailChoreographyDecision other && Equals(other);

        public override int GetHashCode() =>
            HashCode.Combine(ShouldPlayFullCardEntrance, ShouldGlideChartInPlace);
    }

    /// <summary>
    /// Shared anti-jitter hover handoff and Detail Card entrance vs in-place switch policy.
    /// </summary>
    public static class HoverTransitionPolicy
    {
        public const int RowHandoffGraceMilliseconds = 55;
        public const int TransientDetailDismissMilliseconds = 140;

        public static DetailChoreographyDecision DecideDetailChoreography(
            string? previousChoreographedItemId,
            string newItemId,
            bool wasDetailCardVisible,
            bool dynamicEffectsEnabled)
        {
            if (!dynamicEffectsEnabled || string.Equals(previousChoreographedItemId, newItemId, StringComparison.Ordinal))
            {
                return new DetailChoreographyDecision
                {
                    ShouldPlayFullCardEntrance = false,
                    ShouldGlideChartInPlace = false
                };
            }

            if (wasDetailCardVisible)
            {
                return new DetailChoreographyDecision
                {
                    ShouldPlayFullCardEntrance = false,
                    ShouldGlideChartInPlace = true
                };
            }

            return new DetailChoreographyDecision
            {
                ShouldPlayFullCardEntrance = true,
                ShouldGlideChartInPlace = false
            };
        }

        public static bool ShouldClearHoveredKeyAfterGrace(string? currentHoveredKey, string exitedKey) =>
            string.Equals(currentHoveredKey, exitedKey, StringComparison.Ordinal);

        public static bool ShouldDismissTransientDetail(
            bool hasPinnedItem,
            string? currentHoveredRowId,
            bool isCursorInsideDetailCard) =>
            !hasPinnedItem && currentHoveredRowId == null && !isCursorInsideDetailCard;
    }
}
