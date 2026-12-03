import Testing

@testable import LociMobileUI

struct PaperGrainTests {
  @Test func theSameSeedPressesTheSameGrain() {
    #expect(PaperGrain(seed: 7).pixels == PaperGrain(seed: 7).pixels)
    #expect(PaperGrain(seed: 7).pixels != PaperGrain(seed: 8).pixels)
  }

  @Test func theGrainIsEvenSoNoPatchOfThePaperLooksDirty() {
    let grain = PaperGrain(seed: 7)
    #expect(grain.pixels.count == grain.side * grain.side)
    let half = grain.pixels.count / 2
    let mean = { (pixels: ArraySlice<UInt8>) in Double(pixels.reduce(0) { $0 + Int($1) }) / Double(pixels.count) }
    let top = mean(grain.pixels[..<half])
    let bottom = mean(grain.pixels[half...])
    #expect(abs(top - bottom) < 4)
    #expect((100...155).contains(top))
  }

  @Test func theGrainBecomesAnImageTheSizeOfItsSquare() {
    let image = PaperGrain(seed: 7, side: 32).image
    #expect(image?.width == 32)
    #expect(image?.height == 32)
  }
}
