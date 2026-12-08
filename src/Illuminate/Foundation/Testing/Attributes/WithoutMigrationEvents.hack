namespace Illuminate\Foundation\Testing\Attributes;

// Runs a test case's migrations without dispatching migration events.
// Laravel also allows it on a test method; Hack attributes are declared
// per target kind, and the migrations run once per test case here.
final class WithoutMigrationEvents implements \HH\ClassAttribute {
    public function __construct()[] {}
}
