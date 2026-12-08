namespace Illuminate\Testing;

use type Illuminate\Testing\Constraints\ArraySubset;
use type Illuminate\Testing\Exceptions\InvalidArgumentException;

/**
 * Laravel's Assert over PHPUnit's, which HackCompat\Testing\Assert stands
 * in for. Hack arrays have no ArrayAccess counterpart here, so the subset
 * and the array must be Hack containers.
 */
abstract class Assert extends \HackCompat\Testing\Assert {
    // Asserts that an array has a specified subset.
    public static function assertArraySubset(
        mixed $subset,
        mixed $array,
        bool $checkForIdentity = false,
        string $msg = '',
    ): void {
        if (!($subset is KeyedContainer<_, _>))
            throw InvalidArgumentException::create(1, 'array or ArrayAccess');
        if (!($array is KeyedContainer<_, _>))
            throw InvalidArgumentException::create(2, 'array or ArrayAccess');
        $constraint = new ArraySubset($subset, $checkForIdentity);
        self::assertThat($array, $constraint, $msg);
    }
}
