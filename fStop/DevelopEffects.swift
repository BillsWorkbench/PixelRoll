import CoreImage

// Kernels are compiled once; all effects retain the input's bounds and alpha.
nonisolated enum DevelopEffects {
    private static let pupilCorrection = CIColorKernel(source: """
        kernel vec4 fStopCorrectPupil(__sample pixel, vec2 center, float radius, float darkening) {
            vec4 color = unpremultiply(pixel);
            float nearby = 1.0 - smoothstep(radius * 0.55, radius, distance(destCoord(), center));
            float neutral = max(color.g, color.b);
            float redness = smoothstep(0.04, 0.18, color.r - neutral);
            float mask = nearby * redness;
            color.r = mix(color.r, neutral, mask);
            color.rgb *= 1.0 - darkening * mask * 0.85;
            return premultiply(color);
        }
        """)!

    static func removeRedEye(_ input: CIImage, spots: [RedEyeSpot]) -> CIImage {
        let extent = input.extent
        return spots.reduce(input) { image, spot in
            let center = CIVector(x: extent.minX + spot.x * extent.width, y: extent.minY + spot.y * extent.height)
            return pupilCorrection.apply(extent: extent, arguments: [image, center, spot.radius * min(extent.width, extent.height), spot.darkening ?? 0]) ?? image
        }
    }

    private static let protectNoiseEdges = CIColorKernel(source: """
        kernel vec4 fStopProtectNoiseEdges(__sample original, __sample filtered, __sample guide) {
            vec4 source = unpremultiply(original);
            vec4 denoised = unpremultiply(filtered);
            vec3 weights = vec3(0.2126, 0.7152, 0.0722);
            float edge = abs(dot(source.rgb - unpremultiply(guide).rgb, weights));
            float keepDetail = smoothstep(0.02, 0.075, edge);
            return premultiply(vec4(mix(denoised.rgb, source.rgb, keepDetail), source.a));
        }
        """)

    static func reduceNoise(_ input: CIImage, luminance: Double, color: Double) -> CIImage {
        guard luminance > 0 || color > 0 else { return input }
        let extent = input.extent
        let scale = max(1, min(3, max(extent.width, extent.height) / 2560))
        let radius = max(1.5, color / 100 * 3) * scale
        let guide = input.clampedToExtent()
            .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": radius])
            .cropped(to: extent)
        var filtered = input
        if color > 0 {
            let chroma = guide.applyingFilter("CIColorBlendMode", parameters: [kCIInputBackgroundImageKey: input])
            let amount = min(1, color / 100 * 1.25)
            let mask = CIImage(color: CIColor(red: amount, green: amount, blue: amount)).cropped(to: extent)
            filtered = chroma.applyingFilter("CIBlendWithMask", parameters: [
                kCIInputBackgroundImageKey: input, kCIInputMaskImageKey: mask
            ])
        }
        if luminance > 0 {
            let smooth = filtered.clampedToExtent().applyingFilter("CINoiseReduction", parameters: [
                "inputNoiseLevel": luminance / 100 * 0.1, "inputSharpness": 0
            ]).cropped(to: extent)
            filtered = smooth.applyingFilter("CILuminosityBlendMode", parameters: [kCIInputBackgroundImageKey: filtered])
        }
        return protectNoiseEdges?.apply(extent: extent, arguments: [input, filtered, guide]) ?? filtered
    }

    private static let haze = CIColorKernel(source: """
        kernel vec4 fStopHaze(__sample image, __sample dark, float amount) {
            vec4 p = unpremultiply(image);
            vec3 air = vec3(0.95);
            if (amount < 0.0) { return premultiply(vec4(mix(p.rgb, air, -amount * 0.35), p.a)); }
            float transmission = clamp(1.0 - amount * 0.75 * dark.r / 0.95, 0.35, 1.0);
            return premultiply(vec4(clamp((p.rgb-air)/transmission+air, 0.0, 1.0), p.a));
        }
        """)!
    private static let channels = CIColorKernel(source: """
        kernel vec4 fStopChannels(__sample red, __sample original, __sample blue) {
            vec4 r = unpremultiply(red), g = unpremultiply(original), b = unpremultiply(blue);
            return premultiply(vec4(r.r, g.g, b.b, g.a));
        }
        """)!
    private static let distortion = CIWarpKernel(source: """
        kernel vec2 fStopDistortion(vec2 center, vec2 halfSize, float amount) {
            vec2 p = (destCoord()-center)/halfSize;
            float radius = dot(p,p)*0.5;
            float zoom = 1.0 + max(amount, 0.0);
            return center + p*halfSize*(1.0+amount*radius)/zoom;
        }
        """)!
    static func presence(_ input: CIImage, settings s: PhotoAdjustments) -> CIImage {
        var image = input
        let scale = max(input.extent.width, input.extent.height)/2560
        for (amount, radius, strength) in [(s.texture, 2.0, 0.75), (s.clarity, 28.0, 0.45)] where amount != 0 {
            let extent = image.extent
            if amount > 0 {
                image = image.clampedToExtent().applyingFilter("CIUnsharpMask", parameters: ["inputRadius": max(0.25, radius*scale), "inputIntensity": amount/100*strength]).cropped(to: extent)
            } else {
                let blurred = image.clampedToExtent().applyingFilter("CIGaussianBlur", parameters: ["inputRadius": max(0.25, radius*scale)]).cropped(to: extent)
                let weight = -amount/100*strength
                let mask = CIImage(color: CIColor(red: weight, green: weight, blue: weight)).cropped(to: extent)
                image = blurred.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: mask])
            }
        }
        if s.dehaze != 0 {
            // Local dark-channel transmission, with a neutral atmospheric-light assumption.
            let extent = image.extent
            let dark = image.clampedToExtent().applyingFilter("CIMinimumComponent")
                .applyingFilter("CIMorphologyMinimum", parameters: ["inputRadius": max(1, 10*scale)])
                .applyingFilter("CIGaussianBlur", parameters: ["inputRadius": max(1, 8*scale)]).cropped(to: extent)
            image = haze.apply(extent: extent, arguments: [image, dark, s.dehaze/100]) ?? CIImage.empty()
        }
        return image
    }
    static func lens(_ input: CIImage, settings s: PhotoAdjustments) -> CIImage {
        var image = input
        let extent = input.extent, center = CIVector(x: extent.midX, y: extent.midY)
        if s.distortion != 0 {
            let clamped = image.clampedToExtent()
            image = distortion.apply(extent: extent, roiCallback: { _, _ in extent }, image: clamped,
                arguments: [center, CIVector(x: extent.width/2, y: extent.height/2), s.distortion/100*0.15]) ?? CIImage.empty()
        }
        if s.redFringe != 0 || s.blueFringe != 0 {
            func shifted(_ amount: Double) -> CIImage {
                let scale = 1+amount/2000
                let transform = CGAffineTransform(translationX: extent.midX, y: extent.midY)
                    .scaledBy(x: scale, y: scale).translatedBy(x: -extent.midX, y: -extent.midY)
                return image.clampedToExtent().transformed(by: transform).cropped(to: extent)
            }
            image = channels.apply(extent: extent, arguments: [shifted(s.redFringe), image, shifted(s.blueFringe)]) ?? CIImage.empty()
        }
        if s.vignette != 0 {
            // Exposure compensation grows smoothly from zero in the center to the edge.
            let amount = abs(s.vignette)/100
            let exposed = image.applyingFilter("CIExposureAdjust", parameters: ["inputEV": s.vignette/100*2])
            let mask = CIFilter(name: "CIRadialGradient", parameters: ["inputCenter": center,
                "inputRadius0": min(extent.width, extent.height)*0.15,
                "inputRadius1": hypot(extent.width, extent.height)*0.5,
                "inputColor0": CIColor.black, "inputColor1": CIColor.white])!.outputImage!.cropped(to: extent)
            // Amount is already represented by exposure; mask supplies only the spatial falloff.
            if amount > 0 { image = exposed.applyingFilter("CIBlendWithMask", parameters: [kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: mask]) }
        }
        return image.cropped(to: extent)
    }
}
