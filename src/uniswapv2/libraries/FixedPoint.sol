pragma solidity ^0.8.24;

// a library for handling binary fixed point numbers (https://en.wikipedia.org/wiki/Q_(number_format))
// (originally from @uniswap/lib, adapted for Solidity ^0.8)
library FixedPoint {
    // range: [0, 2**112 - 1]
    // resolution: 1 / 2**112
    struct uq112x112 {
        uint224 _x;
    }

    uint8 private constant RESOLUTION = 112;
    uint256 private constant Q112 = 0x10000000000000000000000000000; // 2**112

    // encode a uint112 as a UQ112x112
    function encode(uint112 x) internal pure returns (uq112x112 memory) {
        return uq112x112(uint224(x) << RESOLUTION);
    }

    // returns a UQ112x112 which represents the ratio of the numerator to the denominator
    // equivalent to encode(numerator).div(denominator)
    function fraction(uint112 numerator, uint112 denominator) internal pure returns (uq112x112 memory) {
        require(denominator > 0, 'FixedPoint: DIV_BY_ZERO');
        return uq112x112((uint224(numerator) << RESOLUTION) / denominator);
    }

    // multiply a UQ112x112 by a uint, returning a UQ112x112
    // reverts on overflow
    function mul(uq112x112 memory self, uint256 y) internal pure returns (uq112x112 memory) {
        uint256 z;
        unchecked {
            z = uint256(self._x) * y;
        }
        require(y == 0 || z / y == uint256(self._x), 'FixedPoint: MULTIPLICATION_OVERFLOW');
        return uq112x112(uint224(z / Q112));
    }

    // decode a UQ112x112 into a uint112 by truncating after the radix point
    function decode(uq112x112 memory self) internal pure returns (uint112) {
        return uint112(self._x >> RESOLUTION);
    }

    // decode a UQ112x112 into a uint144 by truncating after the radix point
    function decode144(uq112x112 memory self) internal pure returns (uint144) {
        return uint144(self._x >> RESOLUTION);
    }
}
