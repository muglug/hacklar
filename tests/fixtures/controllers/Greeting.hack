namespace TestControllers;

// A service the container makes for GreetingController's constructor.
final class Greeting {
    public function __construct(public string $word) {}
}
