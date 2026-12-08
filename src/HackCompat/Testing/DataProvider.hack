namespace HackCompat\Testing;

/**
 * PHPUnit's #[DataProvider('name')]: the named public method of the test
 * class returns the rows, each a vec of arguments for the test method
 * (keyed rows name the data sets, as in PHPUnit). Unlike PHPUnit's,
 * providers are instance methods: Hack bans dynamic calls to static
 * methods.
 */
final class DataProvider implements \HH\MethodAttribute {
    public function __construct(public string $method) {}
}
