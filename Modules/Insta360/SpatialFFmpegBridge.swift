import Foundation

/// Optional helper command builder for users who also use FFmpeg outside the Mac App Store sandbox.
/// Note: ViralCut Studio ships with a pure-Swift ISOBMFF `SphericalMetadataInjector` so no unsigned
/// FFmpeg binary needs to be bundled for Mac App Store distribution.
public enum SpatialFFmpegBridge: Sendable {
    public static func recommendedInjectCommand(inputPath: String, outputPath: String) -> String {
        """
        ffmpeg -i "\(inputPath)" -c copy -movflags +faststart \
          -metadata:s:v:0 spherical-video="equirectangular" "\(outputPath)"
        """
    }

    public static func recommendedSpatialMediaCommand(inputPath: String, outputPath: String) -> String {
        "python3 -m spatialmedia -i --stereo=none \"\(inputPath)\" \"\(outputPath)\""
    }
}
