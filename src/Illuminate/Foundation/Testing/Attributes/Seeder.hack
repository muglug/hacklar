namespace Illuminate\Foundation\Testing\Attributes;

// The seeder class a test case runs after refreshing the database.
final class Seeder implements \HH\ClassAttribute {
    public function __construct(public string $class)[] {}
}
