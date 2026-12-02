pragma solidity ^0.8.24;

// a library for performing overflow-safe math, courtesy of DappHub (https://github.com/dapphub/ds-math)
// arithmetic is done in an unchecked block so the original revert reasons are preserved on 0.8

library SafeMath {
    function add(uint x, uint y) internal pure returns (uint z) {
        unchecked {
            z = x + y;
        }
        require(z >= x, 'ds-math-add-overflow');
    }

    function sub(uint x, uint y) internal pure returns (uint z) {
        unchecked {
            z = x - y;
        }
        require(z <= x, 'ds-math-sub-underflow');
    }

    function mul(uint x, uint y) internal pure returns (uint z) {
        if (y == 0) return 0;
        unchecked {
            z = x * y;
        }
        require(z / y == x, 'ds-math-mul-overflow');
    }
}
