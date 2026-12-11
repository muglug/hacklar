namespace Hacklar\Test\Laravel\Session;

use type Hacklar\SessionSerialization;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\Request;
use type Illuminate\Session\{ArraySessionHandler, CookieSessionHandler, Store};
use type Illuminate\Support\{MessageBag, Str, ViewErrorBag};

/**
 * Port of laravel/framework tests/Session/SessionStoreTest.php.
 *
 * The handler double is SessionTestHandler, which returns the data a test
 * sets and records reads, writes and destroys for the test to check in
 * place of Mockery expectations. The handler is async, so start, save,
 * migrate, regenerate and invalidate return awaitables. Session values
 * are Hack dicts and vecs, so the serialized fixtures are built from
 * dicts and vecs. Backed enum keys are a Hack enum declared `as string`,
 * which passes as its value.
 *
 * testHandlerNeedsRequest checks that setRequestOnHandler replaces the
 * cookie handler with a copy bound to the request: Laravel calls
 * setRequest on the shared handler, but the manager here shares handlers
 * between concurrent requests.
 *
 * Left out:
 * - The setId(['a']) assertion in testCantSetInvalidId: the ID is typed
 *   ?string.
 * - testItIsMacroable: Macroable relies on __call, which Hack does not
 *   have.
 */
final class SessionStoreTest extends TestCase {
    public async function testSessionIsLoadedFromHandler(): Awaitable<void> {
        $session = $this->getSession();
        $handler = self::handler($session);
        $handler->readData = \serialize(dict[
            'foo' => 'bar',
            'bagged' => dict['name' => 'taylor'],
            '123' => 'bax',
        ]);
        await $session->start();

        self::assertSame(vec[$this->getSessionId()], $handler->reads);
        self::assertSame('bar', $session->get('foo'));
        self::assertSame('bax', $session->get('123'));
        self::assertSame('baz', $session->get('bar', 'baz'));
        self::assertTrue($session->has('foo'));
        self::assertTrue($session->has('123'));
        self::assertFalse($session->has('bar'));
        self::assertTrue($session->isStarted());

        $session->put('baz', 'boom');
        self::assertTrue($session->has('baz'));
    }

    // Hack addition: cache() stores items in this session.
    public async function testCacheStoresItemsInTheSession(): Awaitable<void> {
        $session = $this->getSession();
        await $session->cache()->put('foo', 'bar', 60);

        self::assertSame('bar', await $session->cache()->get('foo'));
        self::assertTrue($session->has('_cache'));
    }

    public async function testSessionMigration(): Awaitable<void> {
        $session = $this->getSession();
        $oldId = $session->getId();
        self::assertTrue(await $session->migrate());
        self::assertSame(vec[], self::handler($session)->destroyed);
        self::assertNotEquals($oldId, $session->getId());

        $session = $this->getSession();
        $oldId = $session->getId();
        self::assertTrue(await $session->migrate(true));
        self::assertSame(vec[$oldId], self::handler($session)->destroyed);
        self::assertNotEquals($oldId, $session->getId());
    }

    public async function testSessionRegeneration(): Awaitable<void> {
        $session = $this->getSession();
        $oldId = $session->getId();
        self::assertTrue(await $session->regenerate());
        self::assertSame(vec[], self::handler($session)->destroyed);
        self::assertNotEquals($oldId, $session->getId());
    }

    public function testCantSetInvalidId(): void {
        $session = $this->getSession();
        self::assertTrue($session->isValidId($session->getId()));

        $session->setId(null);
        self::assertNotNull($session->getId());
        self::assertTrue($session->isValidId($session->getId()));

        $session->setId('wrong');
        self::assertNotSame('wrong', $session->getId());
    }

    public async function testSessionInvalidate(): Awaitable<void> {
        $session = $this->getSession();
        $oldId = $session->getId();

        $session->put('foo', 'bar');
        self::assertGreaterThan(0, \HH\Lib\C\count($session->all()));

        $session->flash('name', 'Taylor');
        self::assertTrue($session->has('name'));

        self::assertTrue(await $session->invalidate());
        self::assertSame(vec[$oldId], self::handler($session)->destroyed);

        self::assertFalse($session->has('name'));
        self::assertNotEquals($oldId, $session->getId());
        self::assertCount(0, $session->all());
    }

    public async function testBrandNewSessionIsProperlySaved(
    ): Awaitable<void> {
        $session = $this->getSession();
        $handler = self::handler($session);
        $handler->readData = \serialize(dict[]);
        await $session->start();
        $session->put('foo', 'bar');
        $session->flash('baz', 'boom');
        $session->now('qux', 'norf');
        await $session->save();

        self::assertSame(
            vec[tuple(
                $this->getSessionId(),
                \serialize(dict[
                    '_token' => $session->token(),
                    'foo' => 'bar',
                    'baz' => 'boom',
                    '_flash' => dict[
                        'new' => vec[],
                        'old' => vec['baz'],
                    ],
                ]),
            )],
            $handler->writes,
        );
        self::assertFalse($session->isStarted());
    }

    public async function testSessionIsProperlyUpdated(): Awaitable<void> {
        $session = $this->getSession();
        $handler = self::handler($session);
        $handler->readData = \serialize(dict[
            '_token' => Str::random(40),
            'foo' => 'bar',
            'baz' => 'boom',
            '_flash' => dict[
                'new' => vec[],
                'old' => vec['baz'],
            ],
        ]);
        await $session->start();

        await $session->save();

        self::assertSame(
            vec[tuple(
                $this->getSessionId(),
                \serialize(dict[
                    '_token' => $session->token(),
                    'foo' => 'bar',
                    '_flash' => dict[
                        'new' => vec[],
                        'old' => vec[],
                    ],
                ]),
            )],
            $handler->writes,
        );
        self::assertFalse($session->isStarted());
    }

    public async function testSessionIsReSavedWhenNothingHasChanged(
    ): Awaitable<void> {
        $session = $this->getSession();
        $handler = self::handler($session);
        $handler->readData = \serialize(dict[
            '_token' => Str::random(40),
            'foo' => 'bar',
            'baz' => 'boom',
            '_flash' => dict[
                'new' => vec[],
                'old' => vec[],
            ],
        ]);
        await $session->start();

        await $session->save();

        self::assertSame(
            vec[tuple(
                $this->getSessionId(),
                \serialize(dict[
                    '_token' => $session->token(),
                    'foo' => 'bar',
                    'baz' => 'boom',
                    '_flash' => dict[
                        'new' => vec[],
                        'old' => vec[],
                    ],
                ]),
            )],
            $handler->writes,
        );
        self::assertFalse($session->isStarted());
    }

    public async function testSessionIsReSavedWhenNothingHasChangedExceptSessionId(
    ): Awaitable<void> {
        $session = $this->getSession();
        $handler = self::handler($session);
        $oldId = $session->getId();
        $token = Str::random(40);
        $handler->readData = \serialize(dict[
            '_token' => $token,
            'foo' => 'bar',
            'baz' => 'boom',
            '_flash' => dict[
                'new' => vec[],
                'old' => vec[],
            ],
        ]);
        await $session->start();
        self::assertSame(vec[$oldId], $handler->reads);

        $oldId = $session->getId();
        await $session->migrate();
        $newId = $session->getId();

        self::assertNotEquals($newId, $oldId);

        await $session->save();

        self::assertSame(
            vec[tuple(
                $newId,
                \serialize(dict[
                    '_token' => $token,
                    'foo' => 'bar',
                    'baz' => 'boom',
                    '_flash' => dict[
                        'new' => vec[],
                        'old' => vec[],
                    ],
                ]),
            )],
            $handler->writes,
        );
        self::assertFalse($session->isStarted());
    }

    public function testOldInputFlashing(): void {
        $session = $this->getSession();
        $session->put('boom', 'baz');
        $session->flashInput(dict['foo' => 'bar', 'bar' => 0, 'name' => null]);

        self::assertTrue($session->hasOldInput('foo'));
        self::assertSame('bar', $session->getOldInput('foo'));
        self::assertEquals(0, $session->getOldInput('bar'));
        self::assertFalse($session->hasOldInput('boom'));

        $session->ageFlashData();

        self::assertTrue($session->hasOldInput('foo'));
        self::assertSame('bar', $session->getOldInput('foo'));
        self::assertEquals(0, $session->getOldInput('bar'));
        self::assertFalse($session->hasOldInput('boom'));

        self::assertSame('default', $session->getOldInput('input', 'default'));
        self::assertNull($session->getOldInput('name', 'default'));
    }

    public function testDataFlashing(): void {
        $session = $this->getSession();
        $session->flash('foo', 'bar');
        $session->flash('bar', 0);
        $session->flash('baz');

        self::assertTrue($session->has('foo'));
        self::assertSame('bar', $session->get('foo'));
        self::assertEquals(0, $session->get('bar'));
        self::assertTrue($session->get('baz'));

        $session->ageFlashData();

        self::assertTrue($session->has('foo'));
        self::assertSame('bar', $session->get('foo'));
        self::assertEquals(0, $session->get('bar'));

        $session->ageFlashData();

        self::assertFalse($session->has('foo'));
        self::assertNull($session->get('foo'));
    }

    public function testDataFlashingNow(): void {
        $session = $this->getSession();
        $session->now('foo', 'bar');
        $session->now('bar', 0);

        self::assertTrue($session->has('foo'));
        self::assertSame('bar', $session->get('foo'));
        self::assertEquals(0, $session->get('bar'));

        $session->ageFlashData();

        self::assertFalse($session->has('foo'));
        self::assertNull($session->get('foo'));
    }

    public function testDataMergeNewFlashes(): void {
        $session = $this->getSession();
        $session->flash('foo', 'bar');
        $session->put('fu', 'baz');
        $session->put('_flash.old', vec['qu']);
        self::assertContains('foo', self::keys($session->get('_flash.new')));
        self::assertNotContains('fu', self::keys($session->get('_flash.new')));
        $session->keep(vec['fu', 'qu']);
        self::assertContains('foo', self::keys($session->get('_flash.new')));
        self::assertContains('fu', self::keys($session->get('_flash.new')));
        self::assertContains('qu', self::keys($session->get('_flash.new')));
        self::assertNotContains('qu', self::keys($session->get('_flash.old')));
    }

    public function testReflash(): void {
        $session = $this->getSession();
        $session->flash('foo', 'bar');
        $session->put('_flash.old', vec['foo']);
        $session->reflash();
        self::assertContains('foo', self::keys($session->get('_flash.new')));
        self::assertNotContains('foo', self::keys($session->get('_flash.old')));
    }

    public function testReflashWithNow(): void {
        $session = $this->getSession();
        $session->now('foo', 'bar');
        $session->reflash();
        self::assertContains('foo', self::keys($session->get('_flash.new')));
        self::assertNotContains('foo', self::keys($session->get('_flash.old')));
    }

    public function testOnly(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');
        $session->put('qu', 'ux');
        self::assertEquals(dict['foo' => 'bar', 'qu' => 'ux'], $session->all());
        self::assertEquals(dict['qu' => 'ux'], $session->only(vec['qu']));
    }

    public function testExcept(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');
        $session->put('bar', 'baz');
        $session->put('qu', 'ux');

        self::assertEquals(
            dict['foo' => 'bar', 'qu' => 'ux', 'bar' => 'baz'],
            $session->all(),
        );
        self::assertEquals(
            dict['bar' => 'baz', 'qu' => 'ux'],
            $session->except(vec['foo']),
        );
    }

    public function testReplace(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');
        $session->put('qu', 'ux');
        $session->replace(dict['foo' => 'baz']);
        self::assertSame('baz', $session->get('foo'));
        self::assertSame('ux', $session->get('qu'));
    }

    public function testRemove(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');
        $pulled = $session->remove('foo');
        self::assertFalse($session->has('foo'));
        self::assertSame('bar', $pulled);
    }

    public function testClear(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');

        $session->flush();
        self::assertFalse($session->has('foo'));

        $session->put('foo', 'bar');

        $session->flush();
        self::assertFalse($session->has('foo'));
    }

    public function testIncrement(): void {
        $session = $this->getSession();

        $session->put('foo', 5);
        $foo = $session->increment('foo');
        self::assertEquals(6, $foo);
        self::assertEquals(6, $session->get('foo'));

        $foo = $session->increment('foo', 4);
        self::assertEquals(10, $foo);
        self::assertEquals(10, $session->get('foo'));

        $session->increment('bar');
        self::assertEquals(1, $session->get('bar'));
    }

    public function testDecrement(): void {
        $session = $this->getSession();

        $session->put('foo', 5);
        $foo = $session->decrement('foo');
        self::assertEquals(4, $foo);
        self::assertEquals(4, $session->get('foo'));

        $foo = $session->decrement('foo', 4);
        self::assertEquals(0, $foo);
        self::assertEquals(0, $session->get('foo'));

        $session->decrement('bar');
        self::assertEquals(-1, $session->get('bar'));
    }

    public function testHasOldInputWithoutKey(): void {
        $session = $this->getSession();
        $session->flash('boom', 'baz');
        self::assertFalse($session->hasOldInput());

        $session->flashInput(dict['foo' => 'bar']);
        self::assertTrue($session->hasOldInput());
    }

    public function testHandlerNeedsRequest(): void {
        $session = $this->getSession();
        self::assertFalse($session->handlerNeedsRequest());

        $handler =
            new CookieSessionHandler(new SessionTestEncrypter(), 60, false);
        $session = new Store('test', $handler);
        self::assertTrue($session->handlerNeedsRequest());
        $request = new Request('GET', '/');
        $session->setRequestOnHandler($request);
        self::assertInstanceOf(
            CookieSessionHandler::class,
            $session->getHandler(),
        );
        self::assertNotSame($handler, $session->getHandler());
    }

    public function testToken(): void {
        $session = $this->getSession();
        self::assertEquals($session->token(), $session->token());
    }

    public function testRegenerateToken(): void {
        $session = $this->getSession();
        $token = $session->token();
        $session->regenerateToken();
        self::assertNotEquals($token, $session->token());
    }

    public function testName(): void {
        $session = $this->getSession();
        self::assertEquals($session->getName(), $this->getSessionName());
        $session->setName('foo');
        self::assertSame('foo', $session->getName());
    }

    public function testForget(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');
        self::assertTrue($session->has('foo'));
        $session->forget('foo');
        self::assertFalse($session->has('foo'));

        $session->put('foo', 'bar');
        $session->put('bar', 'baz');
        $session->forget(vec['foo', 'bar']);
        self::assertFalse($session->has('foo'));
        self::assertFalse($session->has('bar'));
    }

    public function testSetPreviousUrl(): void {
        $session = $this->getSession();
        $session->setPreviousUrl('https://example.com/foo/bar');

        self::assertTrue($session->has('_previous.url'));
        self::assertSame(
            'https://example.com/foo/bar',
            $session->get('_previous.url'),
        );

        $url = $session->previousUrl();
        self::assertSame('https://example.com/foo/bar', $url);
    }

    public function testPasswordConfirmed(): void {
        $session = $this->getSession();
        self::assertFalse($session->has('auth.password_confirmed_at'));
        $session->passwordConfirmed();
        self::assertTrue($session->has('auth.password_confirmed_at'));
    }

    public function testKeyPush(): void {
        $session = $this->getSession();
        $session->put('language', dict['PHP' => vec['Laravel']]);
        $session->push('language.PHP', 'Symfony');

        self::assertEquals(
            dict['PHP' => vec['Laravel', 'Symfony']],
            $session->get('language'),
        );
    }

    public function testKeyPull(): void {
        $session = $this->getSession();
        $session->put('name', 'Taylor');

        self::assertSame('Taylor', $session->pull('name'));
        self::assertSame(
            'Taylor Otwell',
            $session->pull('name', 'Taylor Otwell'),
        );
        self::assertNull($session->pull('name'));
    }

    public function testKeyHas(): void {
        $session = $this->getSession();
        $session->put('first_name', 'Mehdi');
        $session->put('last_name', 'Rajabi');

        self::assertTrue($session->has('first_name'));
        self::assertTrue($session->has('last_name'));
        self::assertTrue($session->has('first_name', 'last_name'));
        self::assertTrue($session->has(vec['first_name', 'last_name']));

        self::assertFalse($session->has('first_name', 'foo'));
        self::assertFalse($session->has('foo', 'bar'));
    }

    public function testKeyHasAny(): void {
        $session = $this->getSession();
        $session->put('first_name', 'Mahmoud');
        $session->put('last_name', 'Ramadan');

        self::assertTrue($session->hasAny('first_name'));
        self::assertTrue($session->hasAny('first_name', 'last_name'));
        self::assertTrue($session->hasAny(vec['first_name', 'last_name']));
        self::assertTrue($session->hasAny(vec['first_name', 'middle_name']));

        self::assertFalse($session->hasAny('middle_name'));
        self::assertFalse($session->hasAny('foo', 'bar'));
        self::assertFalse($session->hasAny(vec['foo', 'bar']));
    }

    public function testKeyExists(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');
        self::assertTrue($session->exists('foo'));
        $session->put('baz', null);
        $session->put('hulk', dict['one' => true]);
        self::assertFalse($session->has('baz'));
        self::assertTrue($session->exists('baz'));
        self::assertFalse($session->exists('bogus'));
        self::assertTrue($session->exists(vec['foo', 'baz']));
        self::assertFalse($session->exists(vec['foo', 'baz', 'bogus']));
        self::assertTrue($session->exists(vec['hulk.one']));
        self::assertFalse($session->exists(vec['hulk.two']));
    }

    public function testKeyMissing(): void {
        $session = $this->getSession();
        $session->put('foo', 'bar');
        self::assertFalse($session->missing('foo'));
        $session->put('baz', null);
        $session->put('hulk', dict['one' => true]);
        self::assertFalse($session->has('baz'));
        self::assertFalse($session->missing('baz'));
        self::assertTrue($session->missing('bogus'));
        self::assertFalse($session->missing(vec['foo', 'baz']));
        self::assertTrue($session->missing(vec['foo', 'baz', 'bogus']));
        self::assertFalse($session->missing(vec['hulk.one']));
        self::assertTrue($session->missing(vec['hulk.two']));
    }

    public function testBackedEnumKeyPut(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');

        self::assertSame('Taylor', $session->get('user'));
        self::assertSame('Taylor', $session->get(SessionTestKey::User));
    }

    public function testBackedEnumKeyGet(): void {
        $session = $this->getSession();
        $session->put('user', 'Taylor');

        self::assertSame('Taylor', $session->get(SessionTestKey::User));
        self::assertSame(
            'default',
            $session->get(SessionTestKey::Settings, 'default'),
        );
    }

    public function testBackedEnumKeyHas(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');
        $session->put(SessionTestKey::Settings, 'dark-mode');

        self::assertTrue($session->has(SessionTestKey::User));
        self::assertTrue(
            $session->has(SessionTestKey::User, SessionTestKey::Settings),
        );
        self::assertTrue(
            $session->has(vec[SessionTestKey::User, SessionTestKey::Settings]),
        );
        self::assertFalse($session->has(SessionTestKey::Preference));
    }

    public function testBackedEnumKeyHasAny(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');
        $session->put(SessionTestKey::Settings, 'dark-mode');

        self::assertTrue($session->hasAny(SessionTestKey::User));
        self::assertTrue($session->hasAny('user'));
        self::assertTrue(
            $session->hasAny(
                SessionTestKey::User,
                SessionTestKey::Preference,
                'foo',
            ),
        );
        self::assertTrue(
            $session->hasAny(
                vec[SessionTestKey::User, SessionTestKey::Preference, 'foo'],
            ),
        );

        self::assertFalse($session->hasAny(SessionTestKey::Preference));
        self::assertFalse($session->hasAny('preference'));
        self::assertFalse($session->hasAny(SessionTestKey::Preference, 'foo'));
        self::assertFalse(
            $session->hasAny(vec[SessionTestKey::Preference, 'foo']),
        );
    }

    public function testBackedEnumKeyExists(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');
        $session->put(SessionTestKey::Settings, null);

        self::assertTrue($session->exists(SessionTestKey::User));
        self::assertTrue($session->exists(SessionTestKey::Settings));
        self::assertFalse($session->exists(SessionTestKey::Preference));

        self::assertTrue($session->exists('user'));
        self::assertFalse($session->exists('preference'));
    }

    public function testBackedEnumKeyMissing(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');
        $session->put(SessionTestKey::Settings, null);

        self::assertFalse($session->missing(SessionTestKey::User));
        self::assertFalse($session->missing(SessionTestKey::Settings));
        self::assertTrue($session->missing(SessionTestKey::Preference));

        self::assertFalse($session->missing('user'));
        self::assertTrue($session->missing('preference'));
    }

    public function testBackedEnumKeyForget(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');
        self::assertTrue($session->has('user'));

        $session->forget(SessionTestKey::User);
        self::assertFalse($session->has('user'));

        $session->put(SessionTestKey::User, 'Taylor');
        $session->put(SessionTestKey::Settings, 'dark-mode');
        $session->forget(vec[SessionTestKey::User, SessionTestKey::Settings]);
        self::assertFalse($session->has('user'));
        self::assertFalse($session->has('settings'));
    }

    public function testBackedEnumKeyPull(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');

        self::assertSame('Taylor', $session->pull(SessionTestKey::User));
        self::assertNull($session->pull(SessionTestKey::User));
        self::assertSame(
            'default',
            $session->pull(SessionTestKey::User, 'default'),
        );
    }

    public function testBackedEnumKeyRemember(): void {
        $session = $this->getSession();

        $result = $session->remember(SessionTestKey::User, () ==> 'Taylor');

        self::assertSame('Taylor', $result);
        self::assertSame('Taylor', $session->get('user'));
        self::assertSame(
            'Taylor',
            $session->remember(SessionTestKey::User, () ==> 'Otwell'),
        );
    }

    public function testBackedEnumKeyPush(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, vec['Taylor']);
        $session->push(SessionTestKey::User, 'Otwell');

        self::assertSame(vec['Taylor', 'Otwell'], $session->get('user'));
    }

    public function testBackedEnumKeyIncrement(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 5);

        self::assertSame(6, $session->increment(SessionTestKey::User));
        self::assertSame(6, $session->get('user'));

        self::assertSame(10, $session->increment(SessionTestKey::User, 4));
        self::assertSame(10, $session->get('user'));
    }

    public function testBackedEnumKeyDecrement(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 5);

        self::assertSame(4, $session->decrement(SessionTestKey::User));
        self::assertSame(4, $session->get('user'));
    }

    public function testBackedEnumKeyRemove(): void {
        $session = $this->getSession();
        $session->put(SessionTestKey::User, 'Taylor');

        self::assertSame('Taylor', $session->remove(SessionTestKey::User));
        self::assertFalse($session->has('user'));
    }

    public function testBackedEnumKeyFlash(): void {
        $session = $this->getSession();
        $session->flash(SessionTestKey::User, 'Taylor');
        self::assertTrue($session->has(SessionTestKey::User));
    }

    public function testBackedEnumKeyNow(): void {
        $session = $this->getSession();
        $session->now(SessionTestKey::User, 'Taylor');
        self::assertTrue($session->has(SessionTestKey::User));
    }

    public function testRememberMethodCallsPutAndReturnsDefault(): void {
        $session = $this->getSession();
        $result = $session->remember('foo', () ==> 'bar');
        self::assertSame('bar', $session->get('foo'));
        self::assertSame('bar', $result);
    }

    public function testRememberMethodReturnsPreviousValueIfItAlreadySets(
    ): void {
        $session = $this->getSession();
        $session->put('key', 'foo');
        $result = $session->remember('key', () ==> 'bar');
        self::assertSame('foo', $session->get('key'));
        self::assertSame('foo', $result);
    }

    public async function testValidationErrorsCanBeSerializedAsJson(
    ): Awaitable<void> {
        $session = $this->getSession(SessionSerialization::JSON);
        $handler = self::handler($session);
        $handler->readData = \serialize(dict[]);
        await $session->start();
        $errorBag = new ViewErrorBag();
        $session->put('errors', $errorBag);
        $messageBag = new MessageBag(dict[
            'first_name' => vec[
                'Your first name is required',
                'Your first name must be at least 1 character',
            ],
        ]);
        $messageBag->setFormat('<p>:message</p>');
        $errorBag->put('default', $messageBag);

        await $session->save();

        self::assertSame(
            vec[tuple(
                $this->getSessionId(),
                \json_encode(dict[
                    '_token' => $session->token(),
                    'errors' => dict[
                        'default' => dict[
                            'format' => '<p>:message</p>',
                            'messages' => dict[
                                'first_name' => vec[
                                    'Your first name is required',
                                    'Your first name must be at least 1 character',
                                ],
                            ],
                        ],
                    ],
                    '_flash' => dict[
                        'old' => vec[],
                        'new' => vec[],
                    ],
                ]) as string,
            )],
            $handler->writes,
        );
        self::assertFalse($session->isStarted());
    }

    public async function testValidationErrorsCanBeReadAsJson(
    ): Awaitable<void> {
        $session = $this->getSession(SessionSerialization::JSON);
        $handler = self::handler($session);
        $handler->readData = \json_encode(dict[
            'errors' => dict[
                'default' => dict[
                    'format' => '<p>:message</p>',
                    'messages' => dict[
                        'first_name' => vec[
                            'Your first name is required',
                            'Your first name must be at least 1 character',
                        ],
                    ],
                ],
            ],
        ]) as string;
        await $session->start();
        self::assertSame(vec[$this->getSessionId()], $handler->reads);

        $errors = $session->get('errors');

        self::assertInstanceOf(ViewErrorBag::class, $errors);
        $bags = ($errors as ViewErrorBag)->getBags();
        self::assertArrayHasKey('default', $bags);
        $default = $bags['default'] ?? null;
        self::assertInstanceOf(MessageBag::class, $default);
        $default as nonnull;
        self::assertSame('<p>:message</p>', $default->getFormat());
        self::assertEquals(
            dict[
                'first_name' => vec[
                    'Your first name is required',
                    'Your first name must be at least 1 character',
                ],
            ],
            $default->getMessages(),
        );
    }

    public async function testInvalidUtf8DoesNotEmptyJsonSerializedSession(
    ): Awaitable<void> {
        $handler = new ArraySessionHandler(10);
        $session = new Store(
            'name',
            $handler,
            $this->getSessionId(),
            SessionSerialization::JSON,
        );
        await $session->start();
        $session->put('login_web_59ba36addc2b2f9401580f014c7f58ea4e30989d', 1);
        $session->put('url.intended', "https://laravel.com/\xB1");
        $token = $session->token();
        await $session->save();

        $session = new Store(
            'name',
            $handler,
            $this->getSessionId(),
            SessionSerialization::JSON,
        );
        await $session->start();

        self::assertSame(
            1,
            $session->get('login_web_59ba36addc2b2f9401580f014c7f58ea4e30989d'),
        );
        self::assertSame($token, $session->token());
        self::assertSame(
            "https://laravel.com/\u{FFFD}",
            $session->get('url.intended'),
        );
    }

    public function getSession(
        SessionSerialization $serialization = SessionSerialization::PHP,
    ): Store {
        return new Store(
            $this->getSessionName(),
            new SessionTestHandler(),
            $this->getSessionId(),
            $serialization,
        );
    }

    public function getSessionId(): string {
        return 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    }

    public function getSessionName(): string {
        return 'name';
    }

    private static function handler(Store $session): SessionTestHandler {
        return $session->getHandler() as SessionTestHandler;
    }

    // The flash key list, which PHPUnit's assertContains reads as an array.
    private static function keys(mixed $value): vec<mixed> {
        return $value is Traversable<_> ? vec($value) : vec[];
    }
}

enum SessionTestKey: string as string {
    User = 'user';
    Settings = 'settings';
    Preference = 'preference';
}

<<__EntryPoint>>
async function laravel_session_session_store_test(): Awaitable<void> {
    await (new SessionStoreTest())->run();
}
