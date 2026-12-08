namespace Hacklar\Test\Laravel;

/**
 * The base of the ported laravel/framework tests: PHPUnit's TestCase and
 * assertions, as HackCompat\Testing provides them. Tests that need the
 * application extend Illuminate\Foundation\Testing\TestCase instead.
 */
abstract class TestCase extends \HackCompat\Testing\TestCase {}
