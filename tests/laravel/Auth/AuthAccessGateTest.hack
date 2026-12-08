namespace Hacklar\Test\Laravel\Auth;

use namespace HH\Lib\Vec;
use type HackCompat\Auth\{Policy, PolicyDefaults};
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Auth\Access\{
    AuthorizationDecision,
    AuthorizationException,
    Gate,
    HandlesAuthorization,
    Response,
};

/**
 * Port of laravel/framework tests/Auth/AuthAccessGateTest.php.
 *
 * The user is an identity string: upstream's user with id 1 is '1', its
 * admin user is 'admin' (getBasicGate(true)), and a guest is null. Gates
 * take their arguments as one value, so a check without arguments passes
 * null, and several arguments are a vec. Callbacks that upstream gives a
 * nullable user parameter are registered with defineAllowingGuests,
 * beforeAllowingGuests, afterAllowingGuests and Policy::guestAbilities.
 * Policies are Policy objects whose abilities() map method names to
 * callbacks, and $_SERVER flags are static properties or Refs.
 * expectExceptionObject compares the message and the code; a string code
 * is read from the exception's response, as Hack exception codes are ints.
 *
 * Left out:
 * - testClassesCanBeDefinedAsCallbacksUsingAtNotation,
 *   testInvokableClassesCanBeDefined, testGatesCanBeDefinedUsingAnArrayCallback
 *   and testClassesCanBeDefinedAsCallbacksUsingAtNotationForGuests:
 *   'Class@method' strings, invokable objects and [object, method] arrays
 *   are dynamic calls; callbacks are closures or static method pointers.
 * - testDefineSecondParameterShouldBeStringOrCallable: the type checker
 *   rejects a callback that is not callable.
 * - testAllowIfAuthorizesTruthy and testDenyIfAuthorizesFalsy: conditions
 *   are typed bool.
 * - testAllowIfCallbackAcceptsGuestsWhenUnauthenticated and
 *   testDenyIfCallbackAcceptsGuestsWhenUnauthenticated: a condition
 *   callback takes a non-null identity, and guests deny without calling it.
 */
final class AuthAccessGateTest extends TestCase {
    public function testBasicClosuresCanBeDefined(): void {
        $gate = $this->getBasicGate();

        $gate->define('foo', ($_user, $_) ==> true);
        $gate->define('bar', ($_user, $_) ==> false);

        self::assertTrue($gate->check('foo', null));
        self::assertFalse($gate->check('bar', null));
    }

    public function testBeforeCanTakeAnArrayCallbackAsObject(): void {
        $gate = $this->getGuestGate();
        $callback = new AccessGateTestBeforeCallback();

        $gate->beforeAllowingGuests(
            ($user, $ability, $arguments) ==>
                $callback->allowEverything($user, $ability, $arguments),
        );

        self::assertTrue($gate->check('anything', null));
    }

    public function testBeforeCanTakeAnArrayCallbackAsObjectStatic(): void {
        $gate = $this->getGuestGate();

        $gate->beforeAllowingGuests(
            AccessGateTestBeforeCallback::allowEverythingStatically<>,
        );

        self::assertTrue($gate->check('anything', null));
    }

    public function testBeforeCanTakeAnArrayCallbackWithStaticMethod(): void {
        $gate = $this->getGuestGate();

        $gate->beforeAllowingGuests(
            AccessGateTestBeforeCallback::allowEverythingStatically<>,
        );

        self::assertTrue($gate->check('anything', null));
    }

    public function testBeforeCanAllowGuests(): void {
        $gate = $this->getGuestGate();

        $gate->beforeAllowingGuests(($_user, $_ability, $_) ==> true);

        self::assertTrue($gate->check('anything', null));
    }

    public function testAfterCanAllowGuests(): void {
        $gate = $this->getGuestGate();

        $gate->afterAllowingGuests(($_user, $_ability, $_result, $_) ==> true);

        self::assertTrue($gate->check('anything', null));
    }

    public function testClosuresCanAllowGuestUsers(): void {
        $gate = $this->getGuestGate();

        $gate->defineAllowingGuests('foo', ($_user, $_) ==> true);
        $gate->define('bar', ($_user, $_) ==> false);

        self::assertTrue($gate->check('foo', null));
        self::assertFalse($gate->check('bar', null));
    }

    public function testPoliciesCanAllowGuests(): void {
        AccessGateTestPolicyThatAllowsGuests::$testBefore = null;

        $gate = $this->getGuestGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyThatAllowsGuests(),
        );

        self::assertTrue($gate->check('edit', new AccessGateTestDummy()));
        self::assertFalse($gate->check('update', new AccessGateTestDummy()));
        self::assertTrue(AccessGateTestPolicyThatAllowsGuests::$testBefore);

        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyThatAllowsGuests(),
        );

        self::assertTrue($gate->check('edit', new AccessGateTestDummy()));
        self::assertTrue($gate->check('update', new AccessGateTestDummy()));

        AccessGateTestPolicyThatAllowsGuests::$testBefore = null;
    }

    public function testPolicyBeforeNotCalledWithGuestsIfItDoesntAllowThem(
    ): void {
        AccessGateTestPolicyWithNonGuestBefore::$testBefore = false;

        $gate = $this->getGuestGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithNonGuestBefore(),
        );

        self::assertTrue($gate->check('edit', new AccessGateTestDummy()));
        self::assertFalse($gate->check('update', new AccessGateTestDummy()));
        self::assertFalse(AccessGateTestPolicyWithNonGuestBefore::$testBefore);
    }

    public function testBeforeAndAfterCallbacksCanAllowGuests(): void {
        $gateBefore = new \HH\Lib\Ref(false);
        $gateBefore2 = new \HH\Lib\Ref(false);
        $gateAfter = new \HH\Lib\Ref(false);
        $gateAfter2 = new \HH\Lib\Ref(false);

        $gate = $this->getGuestGate();

        $gate->beforeAllowingGuests(($_user, $_ability, $_) ==> {
            $gateBefore->value = true;
            return null;
        });

        $gate->afterAllowingGuests(($_user, $_ability, $_result, $_) ==> {
            $gateAfter->value = true;
            return null;
        });

        $gate->before(($_user, $_ability, $_) ==> {
            $gateBefore2->value = true;
            return null;
        });

        $gate->after(($_user, $_ability, $_result, $_) ==> {
            $gateAfter2->value = true;
            return null;
        });

        $gate->defineAllowingGuests('foo', ($_user, $_) ==> true);

        self::assertTrue($gate->check('foo', null));

        self::assertTrue($gateBefore->value);
        self::assertFalse($gateBefore2->value);
        self::assertTrue($gateAfter->value);
        self::assertFalse($gateAfter2->value);
    }

    public function testResourceGatesCanBeDefined(): void {
        $gate = $this->getBasicGate();

        $gate->resource('test', new AccessGateTestResource());

        $dummy = new AccessGateTestDummy();

        self::assertTrue($gate->check('test.view', null));
        self::assertTrue($gate->check('test.create', null));
        self::assertTrue($gate->check('test.update', $dummy));
        self::assertTrue($gate->check('test.delete', $dummy));
    }

    public function testCustomResourceGatesCanBeDefined(): void {
        $gate = $this->getBasicGate();

        $abilities = dict[
            'ability1' => 'foo',
            'ability2' => 'bar',
        ];

        $gate->resource('test', new AccessGateTestCustomResource(), $abilities);

        self::assertTrue($gate->check('test.ability1', null));
        self::assertTrue($gate->check('test.ability2', null));
    }

    public function testBeforeCallbacksCanOverrideResultIfNecessary(): void {
        $gate = $this->getBasicGate();

        $gate->define('foo', ($_user, $_) ==> true);
        $gate->before(($_user, $ability, $_) ==> {
            self::assertSame('foo', $ability);

            return false;
        });

        self::assertFalse($gate->check('foo', null));
    }

    public function testBeforeCallbacksDontInterruptGateCheckIfNoValueIsReturned(
    ): void {
        $gate = $this->getBasicGate();

        $gate->define('foo', ($_user, $_) ==> true);
        $gate->before(($_user, $_ability, $_) ==> null);

        self::assertTrue($gate->check('foo', null));
    }

    public function testAfterCallbacksAreCalledWithResult(): void {
        $gate = $this->getBasicGate();

        $gate->define('foo', ($_user, $_) ==> true);

        $gate->define('bar', ($_user, $_) ==> false);

        $gate->after(($_user, $ability, $result, $_) ==> {
            if ($ability === 'foo') {
                self::assertTrue($result);
            } else if ($ability === 'bar') {
                self::assertFalse($result);
            } else {
                self::assertNull($result);
            }
            return null;
        });

        self::assertTrue($gate->check('foo', null));
        self::assertFalse($gate->check('bar', null));
        self::assertFalse($gate->check('missing', null));
    }

    public function testAfterCallbacksCanAllowIfNull(): void {
        $gate = $this->getBasicGate();

        $gate->after(($_user, $_ability, $_result, $_) ==> true);

        self::assertTrue($gate->allows('null', null));
    }

    public function testAfterCallbacksDoNotOverridePreviousResult(): void {
        $gate = $this->getBasicGate();

        $gate->define('deny', ($_user, $_) ==> false);

        $gate->define('allow', ($_user, $_) ==> true);

        $gate->after(($_user, $_ability, $result, $_) ==> $result !== true);

        self::assertTrue($gate->allows('allow', null));
        self::assertTrue($gate->denies('deny', null));
    }

    public function testAfterCallbacksDoNotOverrideEachOther(): void {
        $gate = $this->getBasicGate();

        $gate->after(($_user, $ability, $_result, $_) ==> $ability === 'allow');

        $gate->after(($_user, $_ability, $result, $_) ==> $result !== true);

        self::assertTrue($gate->allows('allow', null));
        self::assertTrue($gate->denies('deny', null));
    }

    public function testCanDefineGatesUsingBackedEnum(): void {
        $gate = $this->getBasicGate();

        $gate->define(AbilitiesEnum::VIEW_DASHBOARD, ($_user, $_) ==> true);

        self::assertTrue($gate->allows('view-dashboard', null));
    }

    public function testBackedEnumInAllows(): void {
        $gate = $this->getBasicGate();

        $gate->define(AbilitiesEnum::VIEW_DASHBOARD, ($_user, $_) ==> true);

        self::assertTrue($gate->allows(AbilitiesEnum::VIEW_DASHBOARD, null));
    }

    public function testBackedEnumInDenies(): void {
        $gate = $this->getBasicGate();

        $gate->define(AbilitiesEnum::VIEW_DASHBOARD, ($_user, $_) ==> false);

        self::assertTrue($gate->denies(AbilitiesEnum::VIEW_DASHBOARD, null));
    }

    public function testArrayAbilitiesInAllows(): void {
        $gate = $this->getBasicGate();

        $gate->define('allow_1', ($_user, $_) ==> true);
        $gate->define('allow_2', ($_user, $_) ==> true);
        $gate->define(AbilitiesEnum::VIEW_DASHBOARD, ($_user, $_) ==> true);
        $gate->define('deny', ($_user, $_) ==> false);

        self::assertTrue($gate->allows(vec['allow_1'], null));
        self::assertTrue(
            $gate->allows(
                vec['allow_1', 'allow_2', AbilitiesEnum::VIEW_DASHBOARD],
                null,
            ),
        );
        self::assertFalse(
            $gate->allows(vec['allow_1', 'allow_2', 'deny'], null),
        );
        self::assertFalse(
            $gate->allows(vec['deny', 'allow_1', 'allow_2'], null),
        );
    }

    public function testArrayAbilitiesInDenies(): void {
        $gate = $this->getBasicGate();

        $gate->define('deny_1', ($_user, $_) ==> false);
        $gate->define('deny_2', ($_user, $_) ==> false);
        $gate->define(AbilitiesEnum::VIEW_DASHBOARD, ($_user, $_) ==> false);
        $gate->define('allow', ($_user, $_) ==> true);

        self::assertTrue($gate->denies(vec['deny_1'], null));
        self::assertTrue(
            $gate->denies(
                vec['deny_1', 'deny_2', AbilitiesEnum::VIEW_DASHBOARD],
                null,
            ),
        );
        self::assertTrue($gate->denies(vec['deny_1', 'allow'], null));
        self::assertTrue($gate->denies(vec['allow', 'deny_1'], null));
        self::assertFalse($gate->denies(vec['allow'], null));
    }

    public function testCurrentUserThatIsOnGateAlwaysInjectedIntoClosureCallbacks(
    ): void {
        $gate = $this->getBasicGate();

        $gate->define('foo', ($user, $_) ==> {
            self::assertSame('1', $user);

            return true;
        });

        self::assertTrue($gate->check('foo', null));
    }

    public function testASingleArgumentCanBePassedWhenCheckingAbilities(
    ): void {
        $gate = $this->getBasicGate();

        $dummy = new AccessGateTestDummy();

        $gate->before(($_user, $_ability, $arguments) ==> {
            self::assertSame($dummy, $arguments);
            return null;
        });

        $gate->define('foo', ($_user, $x) ==> {
            self::assertSame($dummy, $x);

            return true;
        });

        $gate->after(($_user, $_ability, $_result, $arguments) ==> {
            self::assertSame($dummy, $arguments);
            return null;
        });

        self::assertTrue($gate->check('foo', $dummy));
    }

    public function testMultipleArgumentsCanBePassedWhenCheckingAbilities(
    ): void {
        $gate = $this->getBasicGate();

        $dummy1 = new AccessGateTestDummy();
        $dummy2 = new AccessGateTestDummy();

        $gate->before(($_user, $_ability, $arguments) ==> {
            self::assertCount(2, $arguments as vec<_>);
            self::assertSame(vec[$dummy1, $dummy2], $arguments);
            return null;
        });

        $gate->define('foo', ($_user, $arguments) ==> {
            $arguments = $arguments as vec<_>;
            self::assertSame($dummy1, $arguments[0]);
            self::assertSame($dummy2, $arguments[1]);

            return true;
        });

        $gate->after(($_user, $_ability, $_result, $arguments) ==> {
            self::assertCount(2, $arguments as vec<_>);
            self::assertSame(vec[$dummy1, $dummy2], $arguments);
            return null;
        });

        self::assertTrue($gate->check('foo', vec[$dummy1, $dummy2]));
    }

    public function testGatesCanBeDefinedUsingAnArrayCallbackWithStaticMethod(
    ): void {
        $gate = $this->getBasicGate();

        $gate->define('foo', AccessGateTestStaticClass::foo<>);

        self::assertTrue($gate->check('foo', null));
    }

    public function testPolicyClassesCanBeDefinedToHandleChecksForGivenType(
    ): void {
        $gate = $this->getBasicGate();

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertTrue($gate->check('update', new AccessGateTestDummy()));
    }

    public function testPolicyClassesHandleChecksForAllSubtypes(): void {
        $gate = $this->getBasicGate();

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertTrue($gate->check('update', new AccessGateTestSubDummy()));
    }

    public function testPolicyClassesHandleChecksForInterfaces(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummyInterface::class,
            new AccessGateTestPolicy(),
        );

        self::assertTrue($gate->check('update', new AccessGateTestSubDummy()));
    }

    public function testPolicyConvertsDashToCamel(): void {
        $gate = $this->getBasicGate();

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertTrue(
            $gate->check('update-dash', new AccessGateTestDummy()),
        );
    }

    public function testPolicyDefaultToFalseIfMethodDoesNotExistAndGateDoesNotExist(
    ): void {
        $gate = $this->getBasicGate();

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertFalse(
            $gate->check('nonexistent_method', new AccessGateTestDummy()),
        );
    }

    public function testPolicyClassesCanBeDefinedToHandleChecksForGivenClassName(
    ): void {
        $gate = $this->getBasicGate(true);

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertTrue(
            $gate->check('create', vec[AccessGateTestDummy::class, true]),
        );
    }

    public function testPoliciesMayHaveBeforeMethodsToOverrideChecks(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithBefore(),
        );

        self::assertTrue($gate->check('update', new AccessGateTestDummy()));
    }

    public function testPoliciesAlwaysOverrideClosuresWithSameName(): void {
        $gate = $this->getBasicGate();

        $gate->define('update', ($_user, $_) ==> {
            self::fail('The policy should decide.');
        });

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertTrue($gate->check('update', new AccessGateTestDummy()));
    }

    public function testPoliciesDeferToGatesIfMethodDoesNotExist(): void {
        $gate = $this->getBasicGate();

        $gate->define('nonexistent_method', ($_user, $_) ==> true);

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertTrue(
            $gate->check('nonexistent_method', new AccessGateTestDummy()),
        );
    }

    public function testForUserMethodAttachesANewUserToANewGateInstance(
    ): void {
        $gate = $this->getBasicGate();

        // Assert that the callback receives the new user with ID of 2 instead of ID of 1...
        $gate->define('foo', ($user, $_) ==> {
            self::assertSame('2', $user);

            return true;
        });

        self::assertTrue($gate->forUser('2')->check('foo', null));
    }

    public function testForUserMethodAttachesANewUserToANewGateInstanceWithGuessCallback(
    ): void {
        $gate = $this->getBasicGate();

        $gate->define('foo', ($_user, $_) ==> true);

        $counter = new \HH\Lib\Ref(0);
        $gate->guessPolicyNamesUsing($_class ==> {
            $counter->value++;
            return null;
        });
        $gate->getPolicyFor('fooClass');
        self::assertSame(1, $counter->value);

        // now the guesser callback should be present on the new gate as well
        $newGate = $gate->forUser('1');

        $newGate->getPolicyFor('fooClass');
        self::assertSame(2, $counter->value);

        $newGate->getPolicyFor('fooClass');
        self::assertSame(3, $counter->value);
    }

    public function testForUserMethodPreservesDefaultDenialResponse(): void {
        $gate = $this->getBasicGate();

        $gate->define('view-secret', ($_user, $_) ==> false);
        $gate->defaultDenialResponse(Response::denyAsNotFound('Not found'));

        $response = $gate->forUser('2')->inspect('view-secret', null);

        self::assertTrue($response->denied());
        self::assertSame('Not found', $response->message());
        self::assertSame(404, $response->status());
    }

    public function testAuthorizeThrowsUnauthorizedException(): void {
        $gate = $this->getBasicGate();

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        self::assertThrowsAuthorization(
            'You are not an admin.',
            0,
            () ==> $gate->authorize('create', new AccessGateTestDummy()),
        );
    }

    public function testAuthorizeThrowsUnauthorizedExceptionWithCustomStatusCode(
    ): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithCode(),
        );

        self::assertThrowsAuthorization(
            'Not allowed to view as it is not published.',
            'unpublished',
            () ==> $gate->authorize('view', new AccessGateTestDummy()),
        );
    }

    public function testAuthorizeWithPolicyThatReturnsDeniedResponseObjectThrowsException(
    ): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithDeniedResponseObject(),
        );

        self::assertThrowsAuthorization(
            'Not allowed.',
            'some_code',
            () ==> $gate->authorize('create', new AccessGateTestDummy()),
        );
    }

    public function testPolicyThatThrowsAuthorizationExceptionIsCaughtInInspect(
    ): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyThrowingAuthorizationException(),
        );

        $response = $gate->inspect('create', new AccessGateTestDummy());

        self::assertTrue($response->denied());
        self::assertFalse($response->allowed());
        self::assertSame('Not allowed.', $response->message());
        self::assertSame('some_code', $response->code());
    }

    public function testAuthorizeReturnsAllowedResponse(): void {
        $gate = $this->getBasicGate(true);

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        $check = $gate->check('create', new AccessGateTestDummy());
        $response = $gate->authorize('create', new AccessGateTestDummy());

        self::assertInstanceOf(Response::class, $response);
        self::assertNull($response->message());
        self::assertTrue($check);
    }

    public function testResponseReturnsResponseWhenAbilityGranted(): void {
        $gate = $this->getBasicGate(true);

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithCode(),
        );

        $response = $gate->inspect('view', new AccessGateTestDummy());

        self::assertInstanceOf(Response::class, $response);
        self::assertNull($response->message());
        self::assertTrue($response->allowed());
        self::assertFalse($response->denied());
        self::assertNull($response->code());
    }

    public function testResponseReturnsResponseWhenAbilityDenied(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithCode(),
        );

        $response = $gate->inspect('view', new AccessGateTestDummy());

        self::assertInstanceOf(Response::class, $response);
        self::assertSame(
            'Not allowed to view as it is not published.',
            $response->message(),
        );
        self::assertFalse($response->allowed());
        self::assertTrue($response->denied());
        self::assertSame('unpublished', $response->code());
    }

    public function testAuthorizeReturnsAnAllowedResponseForATruthyReturn(
    ): void {
        $gate = $this->getBasicGate();

        $gate->policy(AccessGateTestDummy::class, new AccessGateTestPolicy());

        $response = $gate->authorize('update', new AccessGateTestDummy());

        self::assertInstanceOf(Response::class, $response);
        self::assertNull($response->message());
    }

    public function testAllowIfAuthorizesTrue(): void {
        $response = $this->getBasicGate()->allowIf(true);

        self::assertTrue($response->allowed());
    }

    public function testAllowIfAuthorizesIfGuest(): void {
        $response = $this->getBasicGate()->forUser(null)->allowIf(true);

        self::assertTrue($response->allowed());
    }

    public function testAllowIfAuthorizesCallbackTrue(): void {
        $response = $this->getBasicGate()->allowIf(
            $user ==> {
                self::assertSame('1', $user);

                return true;
            },
            'foo',
            'bar',
        );

        self::assertTrue($response->allowed());
        self::assertSame('foo', $response->message());
        self::assertSame('bar', $response->code());
    }

    public function testAllowIfAuthorizesResponseAllowed(): void {
        $response =
            $this->getBasicGate()->allowIf(Response::allow('foo', 'bar'));

        self::assertTrue($response->allowed());
        self::assertSame('foo', $response->message());
        self::assertSame('bar', $response->code());
    }

    public function testAllowIfAuthorizesCallbackResponseAllowed(): void {
        $response = $this->getBasicGate()
            ->allowIf($_user ==> Response::allow('quz', 'qux'), 'foo', 'bar');

        self::assertTrue($response->allowed());
        self::assertSame('quz', $response->message());
        self::assertSame('qux', $response->code());
    }

    public function testAllowsIfCallbackAcceptsGuestsWhenAuthenticated(): void {
        $response = $this->getBasicGate()->allowIf($user ==> $user is nonnull);

        self::assertTrue($response->allowed());
    }

    public function testAllowIfThrowsExceptionWhenFalse(): void {
        self::assertThrows(
            AuthorizationException::class,
            () ==> $this->getBasicGate()->allowIf(false),
        );
    }

    public function testAllowIfThrowsExceptionWhenCallbackFalse(): void {
        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==>
                $this->getBasicGate()->allowIf($_user ==> false, 'foo', 'bar'),
        );
    }

    public function testAllowIfThrowsExceptionWhenResponseDenied(): void {
        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==> $this->getBasicGate()->allowIf(Response::deny('foo', 'bar')),
        );
    }

    public function testAllowIfThrowsExceptionWhenCallbackResponseDenied(
    ): void {
        self::assertThrowsAuthorization(
            'quz',
            'qux',
            () ==> $this->getBasicGate()->allowIf(
                $_user ==> Response::deny('quz', 'qux'),
                'foo',
                'bar',
            ),
        );
    }

    public function testAllowIfThrowsExceptionIfUnauthenticated(): void {
        $gate = $this->getBasicGate()->forUser(null);

        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==> $gate->allowIf($_user ==> true, 'foo', 'bar'),
        );
    }

    public function testAllowIfThrowsExceptionIfAuthUserExpectedWhenGuest(
    ): void {
        $gate = $this->getBasicGate()->forUser(null);

        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==> $gate->allowIf($user ==> $user !== '', 'foo', 'bar'),
        );
    }

    public function testDenyIfAuthorizesFalse(): void {
        $response = $this->getBasicGate()->denyIf(false);

        self::assertTrue($response->allowed());
    }

    public function testDenyIfAuthorizesIfGuest(): void {
        $response = $this->getBasicGate()->forUser(null)->denyIf(false);

        self::assertTrue($response->allowed());
    }

    public function testDenyIfAuthorizesCallbackFalse(): void {
        $response = $this->getBasicGate()->denyIf(
            $user ==> {
                self::assertSame('1', $user);

                return false;
            },
            'foo',
            'bar',
        );

        self::assertTrue($response->allowed());
        self::assertSame('foo', $response->message());
        self::assertSame('bar', $response->code());
    }

    public function testDenyIfAuthorizesResponseAllowed(): void {
        $response =
            $this->getBasicGate()->denyIf(Response::allow('foo', 'bar'));

        self::assertTrue($response->allowed());
        self::assertSame('foo', $response->message());
        self::assertSame('bar', $response->code());
    }

    public function testDenyIfAuthorizesCallbackResponseAllowed(): void {
        $response = $this->getBasicGate()
            ->denyIf($_user ==> Response::allow('quz', 'qux'), 'foo', 'bar');

        self::assertTrue($response->allowed());
        self::assertSame('quz', $response->message());
        self::assertSame('qux', $response->code());
    }

    public function testDenyIfCallbackAcceptsGuestsWhenAuthenticated(): void {
        $response = $this->getBasicGate()->denyIf($user ==> $user is null);

        self::assertTrue($response->allowed());
    }

    public function testDenyIfThrowsExceptionWhenTrue(): void {
        self::assertThrows(
            AuthorizationException::class,
            () ==> $this->getBasicGate()->denyIf(true),
        );
    }

    public function testDenyIfThrowsExceptionWhenCallbackTrue(): void {
        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==> $this->getBasicGate()->denyIf($_user ==> true, 'foo', 'bar'),
        );
    }

    public function testDenyIfThrowsExceptionWhenResponseDenied(): void {
        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==> $this->getBasicGate()->denyIf(Response::deny('foo', 'bar')),
        );
    }

    public function testDenyIfThrowsExceptionWhenCallbackResponseDenied(
    ): void {
        self::assertThrowsAuthorization(
            'quz',
            'qux',
            () ==> $this->getBasicGate()
                ->denyIf($_user ==> Response::deny('quz', 'qux'), 'foo', 'bar'),
        );
    }

    public function testDenyIfThrowsExceptionIfUnauthenticated(): void {
        $gate = $this->getBasicGate()->forUser(null);

        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==> $gate->denyIf($_user ==> false, 'foo', 'bar'),
        );
    }

    public function testDenyIfThrowsExceptionIfAuthUserExpectedWhenGuest(
    ): void {
        $gate = $this->getBasicGate()->forUser(null);

        self::assertThrowsAuthorization(
            'foo',
            'bar',
            () ==> $gate->denyIf($user ==> $user === '', 'foo', 'bar'),
        );
    }

    // From Integration/Auth/GatePolicyResolutionTest: a UsePolicy attribute
    // names a registered policy instance and beats a parent's policy; a
    // policy registered for the class itself still wins.
    public function testPolicyCanBeGivenByAttribute(): void {
        $gate = $this->getBasicGate();
        $postPolicy = new AccessGateTestPolicy();
        $audioPolicy = new AccessGateTestPolicyWithBefore();
        $gate->policy(AccessGateTestDummy::class, $postPolicy);
        $gate->policy(AccessGateTestStaticClass::class, $audioPolicy);

        self::assertSame(
            $audioPolicy,
            $gate->getPolicyFor(new AccessGateTestAttributedDummy()),
        );
        self::assertSame(
            $postPolicy,
            $gate->getPolicyFor(new AccessGateTestSubDummy()),
        );
        self::assertSame(
            $audioPolicy,
            $gate->resolvePolicy(nameof AccessGateTestPolicyWithBefore),
        );
        self::assertNull($gate->resolvePolicy('Missing\Policy'));

        $gate->policy(AccessGateTestAttributedDummy::class, $postPolicy);
        self::assertSame(
            $postPolicy,
            $gate->getPolicyFor(new AccessGateTestAttributedDummy()),
        );
    }

    private function getBasicGate(bool $isAdmin = false): Gate<mixed> {
        return new Gate<mixed>(() ==> $isAdmin ? 'admin' : '1');
    }

    private function getGuestGate(): Gate<mixed> {
        return new Gate<mixed>(() ==> null);
    }

    public function testAnyAbilityCheckPassesIfAllPass(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithAllPermissions(),
        );

        self::assertTrue(
            $gate->any(vec['edit', 'update'], new AccessGateTestDummy()),
        );
    }

    public function testAnyAbilityCheckPassesIfAtLeastOnePasses(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithMixedPermissions(),
        );

        self::assertTrue(
            $gate->any(vec['edit', 'update'], new AccessGateTestDummy()),
        );
    }

    public function testAnyAbilityCheckFailsIfNonePass(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithNoPermissions(),
        );

        self::assertFalse(
            $gate->any(vec['edit', 'update'], new AccessGateTestDummy()),
        );
    }

    public function testNoneAbilityCheckPassesIfAllFail(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithNoPermissions(),
        );

        self::assertTrue(
            $gate->none(vec['edit', 'update'], new AccessGateTestDummy()),
        );
    }

    public function testEveryAbilityCheckPassesIfAllPass(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithAllPermissions(),
        );

        self::assertTrue(
            $gate->check(vec['edit', 'update'], new AccessGateTestDummy()),
        );
    }

    public function testEveryAbilityCheckFailsIfAtLeastOneFails(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithMixedPermissions(),
        );

        self::assertFalse(
            $gate->check(vec['edit', 'update'], new AccessGateTestDummy()),
        );
    }

    public function testEveryAbilityCheckFailsIfNonePass(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithNoPermissions(),
        );

        self::assertFalse(
            $gate->check(vec['edit', 'update'], new AccessGateTestDummy()),
        );
    }

    public function testAnyAbilitiesCheckUsingBackedEnum(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithAllPermissions(),
        );

        self::assertTrue(
            $gate->any(
                vec['edit', AbilitiesEnum::UPDATE],
                new AccessGateTestDummy(),
            ),
        );
    }

    public function testNoneAbilitiesCheckUsingBackedEnum(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithNoPermissions(),
        );

        self::assertTrue(
            $gate->none(
                vec['edit', AbilitiesEnum::UPDATE],
                new AccessGateTestDummy(),
            ),
        );
    }

    public function testAbilitiesCheckUsingBackedEnum(): void {
        $gate = $this->getBasicGate();

        $gate->policy(
            AccessGateTestDummy::class,
            new AccessGateTestPolicyWithAllPermissions(),
        );

        self::assertTrue(
            $gate->check(
                vec['edit', AbilitiesEnum::UPDATE],
                new AccessGateTestDummy(),
            ),
        );
    }

    <<DataProvider('hasAbilitiesTestDataProvider')>>
    public function testHasAbilities(
        dict<string, string> $abilitiesToSet,
        mixed $abilitiesToCheck,
        bool $expectedHasValue,
    ): void {
        $gate = $this->getBasicGate();

        $gate->resource('test', new AccessGateTestResource(), $abilitiesToSet);

        self::assertEquals(
            $expectedHasValue,
            $gate->has(
                $abilitiesToCheck is string
                    ? $abilitiesToCheck
                    : Vec\map(
                        $abilitiesToCheck as vec<_>,
                        $ability ==> $ability as string,
                    ),
            ),
        );
    }

    public function hasAbilitiesTestDataProvider(): vec<vec<mixed>> {
        $abilities = dict['foo' => 'foo', 'bar' => 'bar'];
        $noAbilities = dict[];

        return vec[
            vec[$abilities, vec['test.foo', 'test.bar'], true],
            vec[$abilities, vec['test.bar', 'test.foo'], true],
            vec[$abilities, vec['test.bar', 'test.foo', 'test.baz'], false],
            vec[$abilities, vec['test.bar'], true],
            vec[$abilities, vec['baz'], false],
            vec[$abilities, vec[''], false],
            vec[$abilities, vec[], true],
            vec[$abilities, 'test.bar', true],
            vec[$abilities, 'test.foo', true],
            vec[$abilities, '', false],
            vec[$noAbilities, '', false],
            vec[$noAbilities, vec[], true],
        ];
    }

    public function testCanSetDenialResponseInConstructor(): void {
        $gate = $this->getGuestGate();

        $gate->defaultDenialResponse(
            Response::denyWithStatus(999, 'my_message', 'abc'),
        );

        $gate->define('foo', ($_user, $_) ==> false);

        $response = $gate->inspect('foo', new AccessGateTestDummy());

        self::assertTrue($response->denied());
        self::assertFalse($response->allowed());
        self::assertSame('my_message', $response->message());
        self::assertSame('abc', $response->code());
        self::assertSame(999, $response->status());
    }

    public function testCanSetDenialResponse(): void {
        $gate = $this->getGuestGate();

        $gate->define('foo', ($_user, $_) ==> false);
        $gate->defaultDenialResponse(
            Response::denyWithStatus(404, 'not_found', 'xyz'),
        );

        $response = $gate->inspect('foo', new AccessGateTestDummy());
        self::assertTrue($response->denied());
        self::assertFalse($response->allowed());
        self::assertSame('not_found', $response->message());
        self::assertSame('xyz', $response->code());
        self::assertSame(404, $response->status());
    }

    // expectExceptionObject(new AuthorizationException($message, $code)).
    private static function assertThrowsAuthorization(
        string $message,
        arraykey $code,
        (function(): mixed) $callback,
    ): void {
        try {
            $callback();
        } catch (AuthorizationException $e) {
            self::assertSame($message, $e->getMessage());
            if ($code is int) {
                self::assertSame($code, $e->getCode());
            } else {
                self::assertSame($code, $e->response()?->code());
            }
            return;
        }
        self::fail('Expected an AuthorizationException.');
    }
}

enum AbilitiesEnum: string as string {
    VIEW_DASHBOARD = 'view-dashboard';
    UPDATE = 'update';
}

final class AccessGateTestStaticClass {
    public static function foo(string $user, mixed $_): bool {
        return $user === '1';
    }
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] Upstream registers a policy for this interface. */
interface AccessGateTestDummyInterface {}

/* HAKANA_IGNORE[MissingFinalOrAbstract] Subclassed by the sub and attributed dummies. */
class AccessGateTestDummy implements AccessGateTestDummyInterface {}

final class AccessGateTestSubDummy extends AccessGateTestDummy {}

<<\Illuminate\Database\Eloquent\Attributes\UsePolicy(
    nameof AccessGateTestPolicyWithBefore,
)>>
final class AccessGateTestAttributedDummy extends AccessGateTestDummy {}

final class AccessGateTestPolicy implements Policy<mixed> {
    use HandlesAuthorization;
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'create' => ($user, $_) ==> $user === 'admin'
                ? $this->allow()
                : $this->deny('You are not an admin.'),
            'update' => ($user, $_) ==> $user !== 'admin',
            'updateDash' => ($_user, $_) ==> true,
        ];
    }
}

final class AccessGateTestPolicyWithBefore implements Policy<mixed> {
    use PolicyDefaults;

    <<__Override>>
    public function before(
        ?string $_user,
        string $_ability,
        mixed $_arguments,
    ): ?AuthorizationDecision {
        return true;
    }

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict['update' => ($_user, $_) ==> false];
    }
}

final class AccessGateTestResource implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'view' => ($_user, $_) ==> true,
            'create' => ($_user, $_) ==> true,
            'update' => ($_user, $_) ==> true,
            'delete' => ($_user, $_) ==> true,
        ];
    }
}

final class AccessGateTestCustomResource implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'foo' => ($_user, $_) ==> true,
            'bar' => ($_user, $_) ==> true,
        ];
    }
}

final class AccessGateTestPolicyWithMixedPermissions implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'edit' => ($_user, $_) ==> false,
            'update' => ($_user, $_) ==> true,
        ];
    }
}

final class AccessGateTestPolicyWithNoPermissions implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'edit' => ($_user, $_) ==> false,
            'update' => ($_user, $_) ==> false,
        ];
    }
}

final class AccessGateTestPolicyWithAllPermissions implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'edit' => ($_user, $_) ==> true,
            'update' => ($_user, $_) ==> true,
        ];
    }
}

final class AccessGateTestPolicyThatAllowsGuests implements Policy<mixed> {
    public static ?bool $testBefore = null;

    // Upstream's before(?stdClass $user) runs for guests too.
    public function before(
        ?string $_user,
        string $_ability,
        mixed $_arguments,
    ): ?AuthorizationDecision {
        self::$testBefore = true;
        return null;
    }

    public function guestAbilities(
    ): dict<string, (function(?string, mixed): AuthorizationDecision)> {
        return dict['edit' => ($_user, $_) ==> true];
    }

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict['update' => ($_user, $_) ==> true];
    }
}

final class AccessGateTestPolicyWithNonGuestBefore implements Policy<mixed> {
    public static bool $testBefore = false;

    // Upstream's before(stdClass $user) is skipped for guests.
    public function before(
        ?string $user,
        string $_ability,
        mixed $_arguments,
    ): ?AuthorizationDecision {
        if ($user is null) return null;
        self::$testBefore = true;
        return null;
    }

    public function guestAbilities(
    ): dict<string, (function(?string, mixed): AuthorizationDecision)> {
        return dict['edit' => ($_user, $_) ==> true];
    }

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict['update' => ($_user, $_) ==> true];
    }
}

final class AccessGateTestBeforeCallback {
    public function allowEverything(
        ?string $_user,
        string $_ability,
        mixed $_arguments,
    ): ?AuthorizationDecision {
        return true;
    }

    public static function allowEverythingStatically(
        ?string $_user,
        string $_ability,
        mixed $_arguments,
    ): ?AuthorizationDecision {
        return true;
    }
}

final class AccessGateTestPolicyWithCode implements Policy<mixed> {
    use HandlesAuthorization;
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'view' => ($user, $_) ==> $user !== 'admin'
                ? $this->deny(
                    'Not allowed to view as it is not published.',
                    'unpublished',
                )
                : true,
        ];
    }
}

final class AccessGateTestPolicyWithDeniedResponseObject
    implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'create' => ($_user, $_) ==>
                Response::deny('Not allowed.', 'some_code'),
        ];
    }
}

final class AccessGateTestPolicyThrowingAuthorizationException
    implements Policy<mixed> {
    use PolicyDefaults;

    public function abilities(
    ): dict<string, (function(string, mixed): AuthorizationDecision)> {
        return dict[
            'create' => ($_user, $_) ==> {
                throw new AuthorizationException('Not allowed.', 'some_code');
            },
        ];
    }
}

<<__EntryPoint>>
async function laravel_auth_access_gate_test(): Awaitable<void> {
    await (new AuthAccessGateTest())->run();
}
