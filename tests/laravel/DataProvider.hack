namespace Hacklar\Test\Laravel;

/**
 * PHPUnit's #[DataProvider('name')]: the named public static method of
 * the test class returns the rows, each a vec of arguments for the test
 * method (keyed rows name the data sets, as in PHPUnit).
 */
final class DataProvider implements \HH\MethodAttribute {
    public function __construct(public string $method) {}
}
