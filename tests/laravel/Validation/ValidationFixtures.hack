namespace Hacklar\Test\Laravel\Validation;

/**
 * Port of laravel/framework tests/Validation/Fixtures/Enums.php and
 * Values.php, shared by the Validation rule tests. Hack has no unbacked
 * enums, so PureEnum and ArrayKeys are left out.
 */
enum ValidationStringStatus: string {
    pending = 'pending';
    done = 'done';
}

enum ValidationIntegerStatus: int {
    pending = 1;
    done = 2;
}

enum ValidationArrayKeysBacked: string {
    key_1 = 'key_1';
    key_2 = 'key_2';
    key_3 = 'key_3';
}

final class ValidationValues
    implements \Illuminate\Contracts\Support\Arrayable<int, int> {
    public function toArray(): dict<int, int> {
        return dict[0 => 1, 1 => 2, 2 => 3, 3 => 4];
    }
}
