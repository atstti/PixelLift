namespace PixelLift.Windows;

internal readonly record struct CropSelection(double Left, double Top, double Right, double Bottom)
{
    public static CropSelection Full => new(0, 0, 1, 1);

    public static CropSelection Between(double x1, double y1, double x2, double y2) =>
        new(Math.Clamp(Math.Min(x1, x2), 0, 1), Math.Clamp(Math.Min(y1, y2), 0, 1),
            Math.Clamp(Math.Max(x1, x2), 0, 1), Math.Clamp(Math.Max(y1, y2), 0, 1));

    public PixelCrop ToPixels(ImageSize source)
    {
        var left = Math.Clamp((int)Math.Round(Left * source.Width), 0, source.Width - 1);
        var top = Math.Clamp((int)Math.Round(Top * source.Height), 0, source.Height - 1);
        var right = Math.Clamp((int)Math.Round(Right * source.Width), left + 1, source.Width);
        var bottom = Math.Clamp((int)Math.Round(Bottom * source.Height), top + 1, source.Height);
        return new(left, top, right - left, bottom - top);
    }
}

internal readonly record struct PixelCrop(int X, int Y, int Width, int Height)
{
    public ImageSize Size => new(Width, Height);
    public bool IsFull(ImageSize size) => X == 0 && Y == 0 && Size == size;

    public PixelCrop FitAspect(int width, int height, bool wholeRatio)
    {
        var a = width;
        var b = height;
        while (b != 0) (a, b) = (b, a % b);
        var unitWidth = width / a;
        var unitHeight = height / a;
        var units = wholeRatio ? Math.Min(Width / unitWidth, Height / unitHeight) : 0;
        // A whole-number ratio avoids distortion. For a tiny selection, use its closest pixel bounds.
        var w = units > 0 ? units * unitWidth
            : Math.Clamp((int)Math.Round(Math.Min(Width, Height * ((double)width / height))), 1, Width);
        var h = units > 0 ? units * unitHeight
            : Math.Clamp((int)Math.Round(Math.Min(Height, Width * ((double)height / width))), 1, Height);
        return new(X + (Width - w) / 2, Y + (Height - h) / 2, w, h);
    }
}

internal readonly record struct FramingPlan(PixelCrop Crop, ImageSize Output, int Scale, bool FixedSize)
{
    public string Suffix => FixedSize ? $"{Output.Width}x{Output.Height}" : $"{Scale}x";

    public int GetCloudScale()
    {
        if (!FixedSize) return Scale;
        var best = 0;
        foreach (var scale in new[] { 2, 4, 8 })
        {
            ImageSize size;
            try { size = Crop.Size.At(scale); }
            catch (InvalidOperationException) { break; }
            best = scale;
            if (size.Width >= Output.Width && size.Height >= Output.Height) break;
        }
        return best != 0 ? best
            : throw new InvalidOperationException("Replicate の出力がサイズ上限を超えます。クロップ範囲を小さくしてください。");
    }
}

internal sealed record FramingOption(string Id, string Label, ImageSize? Size = null);

internal static class Framing
{
    public const string ByScale = "scale";
    public const string Custom = "custom";
    public const string Free = "free";
    public const string Original = "original";

    public static readonly FramingOption[] Presets =
    [
        new(ByScale, "倍率で指定"),
        new("square", "1080 × 1080", new(1080, 1080)),
        new("portrait", "1080 × 1350", new(1080, 1350)),
        new("vertical", "1080 × 1920", new(1080, 1920)),
        new("fhd", "1920 × 1080", new(1920, 1080)),
        new("qhd", "2560 × 1440", new(2560, 1440)),
        new("uhd", "3840 × 2160", new(3840, 2160)),
        new(Custom, "カスタム")
    ];

    public static readonly FramingOption[] Ratios =
    [
        new(Free, "自由"), new(Original, "元画像と同じ"),
        new("1:1", "1:1", new(1, 1)),
        new("4:3", "4:3", new(4, 3)), new("3:4", "3:4", new(3, 4)),
        new("3:2", "3:2", new(3, 2)), new("2:3", "2:3", new(2, 3)),
        new("4:5", "4:5", new(4, 5)),
        new("16:9", "16:9", new(16, 9)), new("9:16", "9:16", new(9, 16))
    ];

    public static FramingPlan Plan(ImageSize source, CropSelection selection, Preferences settings)
    {
        var output = FixedOutput(settings);
        var crop = Crop(source, selection, settings);
        return new(crop, output ?? crop.Size.At(settings.Scale), settings.Scale, output.HasValue);
    }

    public static PixelCrop Crop(ImageSize source, CropSelection selection, Preferences settings)
    {
        var crop = selection.ToPixels(source);
        var output = FixedOutput(settings);
        var aspect = output ?? (settings.AspectRatio == Original ? source : Ratios.FirstOrDefault(ratio => ratio.Id == settings.AspectRatio)?.Size);
        return aspect is ImageSize ratio ? crop.FitAspect(ratio.Width, ratio.Height, output is null) : crop;
    }

    private static ImageSize? FixedOutput(Preferences settings)
    {
        if (settings.OutputPreset == Custom)
        {
            if (!int.TryParse(settings.CustomWidth, out var width) || !int.TryParse(settings.CustomHeight, out var height)
                || width <= 0 || height <= 0)
                throw new InvalidOperationException("カスタムサイズの幅と高さに正の整数を入力してください。");
            return new ImageSize(width, height).At(1);
        }
        return Presets.FirstOrDefault(preset => preset.Id == settings.OutputPreset)?.Size;
    }
}
