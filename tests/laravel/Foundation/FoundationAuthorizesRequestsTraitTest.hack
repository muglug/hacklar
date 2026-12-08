namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Auth\{Policy, PolicyDefaults};
use type Illuminate\Auth\Access\{
    AuthorizationDecision,
    AuthorizationException,
    Gate,
    Response,
};
use type Illuminate\Foundation\Auth\Access\AuthorizesRequests;
use type Illuminate\Support\Facades\{Facade, Gate as GateFacade};

/**
 * Port of laravel/framework tests/Foundation/FoundationAuthorizesRequestsTraitTest.php.
 *
 * Hack differences:
 * - The trait authorizes through the Gate facade, so getBasicGate() swaps
 *   a Gate<mixed> into the facade where Laravel binds the gate contract in
 *   the container. The user resolver returns the identity string '1'.
 * - The callbacks record that they ran in a shared Ref, where Laravel sets
 *   $_SERVER keys.
 * - Abilities are strings: the backed enum is a Hack string enum, whose
 *   values are strings. A class name passed as the ability picks the
 *   policy and is passed to it; Gate::policy() takes a classname, so the
 *   policy is registered under the class name without Laravel's leading
 *   backslash.
 * - The policy is a HackCompat\Auth\Policy mapping method names to
 *   callbacks.
 * - store() takes the class name, as abilities cannot be objects.
 *
 * Left out:
 * - testPolicyMethodMayBeGuessedPassingModelInstance: authorize() takes a
 *   string ability, so a model instance cannot stand in for it; the class
 *   name form is covered by testPolicyMethodMayBeGuessedPassingClassName.
 */
final class FoundationAuthorizesRequestsTraitTest extends TestCase {
    private \HH\Lib\Ref<bool> $called;

    public function __construct() {
        $this->called = new \HH\Lib\Ref(false);
    }

    <<__Override>>
    protected function setUp(): void {
        $this->called->value = false;
    }

    <<__Override>>
    protected function tearDown(): void {
        Facade::clearResolvedInstances();
    }

    public function testBasicGateCheck(): void {
        $gate = $this->getBasicGate();

        $gate->define('baz', ($_user, $_arguments) ==> {
            $this->called->value = true;
            return true;
        });

        $response = (new FoundationTestAuthorizeTraitClass())->authorize('baz');

        self::assertInstanceOf(Response::class, $response);
        self::assertTrue($this->called->value);
    }

    public function testAcceptsBackedEnumAsAbility(): void {
        $gate = $this->getBasicGate();

        $gate->define('baz', ($_user, $_arguments) ==> {
            $this->called->value = true;
            return true;
        });

        $response = (new FoundationTestAuthorizeTraitClass())
            ->authorize(FoundationAuthorizesRequestsTestAbility::BAZ);

        self::assertInstanceOf(Response::class, $response);
        self::assertTrue($this->called->value);
    }

    public function testExceptionIsThrownIfGateCheckFails(): void {
        $gate = $this->getBasicGate();

        $gate->define('baz', ($_user, $_arguments) ==> false);

        try {
            (new FoundationTestAuthorizeTraitClass())->authorize('baz');
            self::fail('Expected an AuthorizationException.');
        } catch (AuthorizationException $e) {
            self::assertSame('This action is unauthorized.', $e->getMessage());
        }
    }

    public function testPoliciesMayBeCalled(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            FoundationAuthorizesRequestTestClass::class,
            new FoundationAuthorizesRequestTestPolicy($this->called),
        );

        $response = (new FoundationTestAuthorizeTraitClass())
            ->authorize('update', new FoundationAuthorizesRequestTestClass());

        self::assertInstanceOf(Response::class, $response);
        self::assertTrue($this->called->value);
    }

    public function testPolicyMethodMayBeGuessedPassingClassName(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            FoundationAuthorizesRequestTestClass::class,
            new FoundationAuthorizesRequestTestPolicy($this->called),
        );

        $response = (new FoundationTestAuthorizeTraitClass())
            ->authorize(nameof FoundationAuthorizesRequestTestClass);

        self::assertInstanceOf(Response::class, $response);
        self::assertTrue($this->called->value);
    }

    public function testPolicyMethodMayBeGuessedAndNormalized(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            FoundationAuthorizesRequestTestClass::class,
            new FoundationAuthorizesRequestTestPolicy($this->called),
        );

        (new FoundationTestAuthorizeTraitClass())
            ->store(nameof FoundationAuthorizesRequestTestClass);

        self::assertTrue($this->called->value);
    }

    private function getBasicGate(): Gate<mixed> {
        $gate = new Gate<mixed>(() ==> '1');
        GateFacade::swap($gate);
        return $gate;
    }
}

final class FoundationAuthorizesRequestTestClass {}

final class FoundationAuthorizesRequestTestPolicy implements Policy<mixed> {
    use PolicyDefaults;

    public function __construct(private \HH\Lib\Ref<bool> $called) {}

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        $allow = ($_user, $_arguments) ==> {
            $this->called->value = true;
            return true;
        };
        return dict[
            'create' => $allow,
            'update' => $allow,
            'testPolicyMethodMayBeGuessedPassingClassName' => $allow,
        ];
    }
}

final class FoundationTestAuthorizeTraitClass {
    use AuthorizesRequests;

    public function store(string $object): void {
        $this->authorize($object);
    }
}

enum FoundationAuthorizesRequestsTestAbility: string as string {
    BAZ = 'baz';
}

<<__EntryPoint>>
async function laravel_foundation_authorizes_requests_trait_test(
): Awaitable<void> {
    await (new FoundationAuthorizesRequestsTraitTest())->run();
}
