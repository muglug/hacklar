namespace Hacklar\Test\Laravel\Integration\Auth;

use type HackCompat\Auth\{Policy, PolicyDefaults};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Access\Gate;
use type Illuminate\Database\Eloquent\Attributes\UsePolicy;

/**
 * Port of laravel/framework tests/Integration/Auth/GatePolicyResolutionTest.php.
 *
 * Hack cannot construct a policy from its class name, so a policy is a
 * registered Policy instance: UsePolicy names one of the gate's registered
 * policies (resolvePolicy() finds it by class), and the guess callback
 * returns the policy itself rather than candidate class names. The
 * attributed classes are plain classes passed as instances, as the
 * attribute is read from the object.
 *
 * Event::fake() in testGateEvaluationEventIsFired becomes a typed
 * dispatcher given to the gate (setEventDispatcher()) that records the
 * GateEvaluated events.
 *
 * Left out:
 * - testPolicyCanBeGuessedUsingClassConventions,
 *   testPolicyCanBeGuessedForParallelClassHierarchies: Laravel derives
 *   Policies\{Class}Policy names and instantiates them; only the guess
 *   callback can supply a policy here.
 * - testPolicyCanBeGuessedMultipleTimes: the callback returns one policy,
 *   not a list of candidate names to try in turn.
 */
final class GatePolicyResolutionTest extends TestCase {
    private ?Gate<mixed> $gate = null;
    private PostPolicy $postPolicy;
    private AudioPostPolicy $audioPostPolicy;
    private AuthenticationTestUserPolicy $userPolicy;

    public function __construct() {
        $this->postPolicy = new PostPolicy();
        $this->audioPostPolicy = new AudioPostPolicy();
        $this->userPolicy = new AuthenticationTestUserPolicy();
    }

    <<__Override>>
    protected function setUp(): void {
        $gate = new Gate<mixed>(() ==> '1');
        // The attributes name these policies; registering them for an
        // unrelated class makes them resolvable without matching a post.
        $gate->policy(PolicyHolderA::class, $this->postPolicy);
        $gate->policy(PolicyHolderB::class, $this->audioPostPolicy);
        $this->gate = $gate;
    }

    private function gate(): Gate<mixed> {
        return $this->gate as nonnull;
    }

    public function testGateEvaluationEventIsFired(): void {
        $events = new \HH\Lib\Ref(
            vec<\Illuminate\Auth\Access\Events\GateEvaluated<mixed>>[],
        );
        $dispatcher = new \Illuminate\Events\Dispatcher<
            \Illuminate\Auth\Access\Events\GateEvaluated<mixed>,
        >();
        $dispatcher->listen(async $event ==> {
            $events->value[] = $event;
        });
        $this->gate()->setEventDispatcher($dispatcher);

        $this->gate()->check('foo', null);

        self::assertCount(1, $events->value);
        self::assertSame('foo', $events->value[0]->ability);
        self::assertSame('1', $events->value[0]->user);
        self::assertNull($events->value[0]->result);
    }

    public function testPolicyCanBeGuessedUsingCallback(): void {
        $this->gate()->guessPolicyNamesUsing($_ ==> $this->userPolicy);

        self::assertInstanceOf(
            AuthenticationTestUserPolicy::class,
            $this->gate()->getPolicyFor(AuthenticationTestUser::class),
        );
    }

    public function testPolicyCanBeGivenByAttribute(): void {
        $this->gate()->guessPolicyNamesUsing($_ ==> null);

        self::assertInstanceOf(
            PostPolicy::class,
            $this->gate()->getPolicyFor(new Post()),
        );
    }

    public function testPolicyGivenByAttributeIsInheritedByChildClasses(
    ): void {
        self::assertInstanceOf(
            PostPolicy::class,
            $this->gate()->getPolicyFor(new ChildPost()),
        );
        self::assertInstanceOf(
            PostPolicy::class,
            $this->gate()->getPolicyFor(new GrandchildPost()),
        );
    }

    public function testPolicyGivenByAttributeOnChildClassOverridesParentAttribute(
    ): void {
        self::assertInstanceOf(
            AudioPostPolicy::class,
            $this->gate()->getPolicyFor(new AudioPost()),
        );
    }

    public function testRegisteredPolicyTakesPrecedenceOverInheritedAttribute(
    ): void {
        $this->gate()->policy(ChildPost::class, $this->audioPostPolicy);

        self::assertInstanceOf(
            AudioPostPolicy::class,
            $this->gate()->getPolicyFor(new ChildPost()),
        );
    }

    public function testGuessedPolicyTakesPrecedenceOverInheritedAttribute(
    ): void {
        $this->gate()->guessPolicyNamesUsing($_ ==> $this->userPolicy);

        self::assertInstanceOf(
            AuthenticationTestUserPolicy::class,
            $this->gate()->getPolicyFor(new ChildPost()),
        );
    }
}

final class AuthenticationTestUser {}

final class PolicyHolderA {}

final class PolicyHolderB {}

<<UsePolicy(nameof PostPolicy), __Sealed(ChildPost::class, AudioPost::class)>>
class Post {}

<<__Sealed(GrandchildPost::class)>>
class ChildPost extends Post {}

final class GrandchildPost extends ChildPost {}

<<UsePolicy(nameof AudioPostPolicy)>>
final class AudioPost extends Post {}

final class PostPolicy implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(): dict<string, (function(
        string,
        mixed,
    ): \Illuminate\Auth\Access\AuthorizationDecision)> {
        return dict[];
    }
}

final class AudioPostPolicy implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(): dict<string, (function(
        string,
        mixed,
    ): \Illuminate\Auth\Access\AuthorizationDecision)> {
        return dict[];
    }
}

final class AuthenticationTestUserPolicy implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(): dict<string, (function(
        string,
        mixed,
    ): \Illuminate\Auth\Access\AuthorizationDecision)> {
        return dict[];
    }
}

<<__EntryPoint>>
async function laravel_integration_auth_gate_policy_resolution_test(
): Awaitable<void> {
    await (new GatePolicyResolutionTest())->run();
}
