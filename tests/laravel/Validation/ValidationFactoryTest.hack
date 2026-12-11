namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\Keyset;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Factory, PresenceVerifierInterface, Validator};

/**
 * Port of laravel/framework tests/Validation/ValidationFactoryTest.php.
 *
 * Hack differences: extensions and replacers are typed callbacks, and
 * closures cannot be compared, so the extension and replacer checks look
 * at the registered rule names; the custom resolver records its call in a
 * Ref rather than $_SERVER; fakeDnsLookups is checked through an email
 * rule's DNS lookup rather than reflection. getRules() holds rule checks,
 * so it is compared by rule name.
 */
final class ValidationFactoryTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Validator::flushState();
    }

    private static function translator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }

    public function testMakeMethodCreatesValidValidator(): void {
        $translator = self::translator();
        $factory = new Factory($translator);
        $validator =
            $factory->make(dict['foo' => 'bar'], dict['baz' => 'boom']);
        self::assertSame($translator, $validator->getTranslator());
        self::assertEquals(dict['foo' => 'bar'], $validator->getData());
        self::assertEquals(
            vec['baz'],
            \HH\Lib\Vec\keys($validator->getRules()),
        );

        $presence = new FakePresenceVerifier();
        $noop = ($_attribute, $_value, $_parameters, $_validator) ==> true;
        $replacer = (
            string $message,
            string $_attribute,
            string $_rule,
            vec<string> $_parameters,
            Validator $_validator,
        ) ==> $message;
        $factory->extend('foo', $noop);
        $factory->extendImplicit('implicit', $noop);
        $factory->extendDependent('dependent', $noop);
        $factory->replacer('replacer', $replacer);
        $factory->setPresenceVerifier($presence);
        $validator = $factory->make(dict[], dict[]);
        self::assertEquals(
            keyset['foo', 'implicit', 'dependent'],
            Keyset\keys($validator->extensions),
        );
        self::assertEquals(
            keyset['replacer'],
            Keyset\keys($validator->replacers),
        );
        self::assertSame($presence, $validator->getPresenceVerifier());

        $presence = new FakePresenceVerifier();
        $factory->extend('foo', $noop, 'foo!');
        $factory->extendImplicit('implicit', $noop, 'implicit!');
        $factory->extendImplicit('dependent', $noop, 'dependent!');
        $factory->setPresenceVerifier($presence);
        $validator = $factory->make(dict[], dict[]);
        self::assertEquals(
            keyset['foo', 'implicit', 'dependent'],
            Keyset\keys($validator->extensions),
        );
        self::assertEquals(
            dict[
                'foo' => 'foo!',
                'implicit' => 'implicit!',
                'dependent' => 'dependent!',
            ],
            $validator->fallbackMessages,
        );
        self::assertSame($presence, $validator->getPresenceVerifier());
    }

    public function testValidateCallsValidateOnTheValidator(): void {
        $factory = new Factory(self::translator());

        $validated = $factory->validate(
            dict['foo' => 'bar', 'baz' => 'boom'],
            dict['foo' => 'required'],
        );

        self::assertEquals(dict['foo' => 'bar'], $validated);
    }

    public function testCustomResolverIsCalled(): void {
        $called = new \HH\Lib\Ref(false);
        $translator = self::translator();
        $factory = new Factory($translator);
        $factory->resolver(
            ($translator, $data, $rules, $_messages, $_attributes) ==> {
                $called->value = true;
                return new Validator($translator, $data, $rules);
            },
        );
        $validator =
            $factory->make(dict['foo' => 'bar'], dict['baz' => 'boom']);

        self::assertTrue($called->value);
        self::assertSame($translator, $validator->getTranslator());
        self::assertEquals(dict['foo' => 'bar'], $validator->getData());
        self::assertEquals(
            vec['baz'],
            \HH\Lib\Vec\keys($validator->getRules()),
        );
    }

    public function testValidateMethodCanBeCalledPublicly(): void {
        $factory = new Factory(self::translator());
        $factory->extend(
            'foo',
            ($attribute, $value, $_parameters, $validator) ==>
                $validator->validateArray($attribute, $value),
        );

        $validator = $factory->make(
            dict['bar' => vec['baz']],
            dict['bar' => Validator::extension('foo')],
        );
        self::assertTrue($validator->passes());
    }

    public function testExcludeAndIncludeUnvalidatedArrayKeys(): void {
        $factory = new Factory(self::translator());
        // check the default behaviour.
        $validator1 = $factory->make(
            dict['key' => vec['val']],
            dict['key' => 'required'],
        );
        self::assertTrue($validator1->excludeUnvalidatedArrayKeys);

        $factory->excludeUnvalidatedArrayKeys();
        $validator2 = $factory->make(
            dict['key' => vec['val']],
            dict['key' => 'required'],
        );
        self::assertTrue($validator2->excludeUnvalidatedArrayKeys);

        $factory->includeUnvalidatedArrayKeys();
        $validator3 = $factory->make(
            dict['key' => vec['val']],
            dict['key' => 'required'],
        );
        self::assertFalse($validator3->excludeUnvalidatedArrayKeys);

        // checks it does not switch behaviour automatically.
        $validator4 = $factory->make(
            dict['key' => vec['val']],
            dict['key' => 'required'],
        );
        self::assertFalse($validator4->excludeUnvalidatedArrayKeys);

        // checks it can switch.
        $factory->excludeUnvalidatedArrayKeys();
        $validator5 = $factory->make(
            dict['key' => vec['val']],
            dict['key' => 'required'],
        );
        self::assertTrue($validator5->excludeUnvalidatedArrayKeys);

        // checks switching does not affect previously created validators.
        self::assertTrue($validator1->excludeUnvalidatedArrayKeys);
        self::assertTrue($validator2->excludeUnvalidatedArrayKeys);
        self::assertFalse($validator3->excludeUnvalidatedArrayKeys);
        self::assertFalse($validator4->excludeUnvalidatedArrayKeys);
    }

    public function testSetContainer(): void {
        $container = new Container();
        $factory = new Factory(self::translator());

        self::assertNull($factory->getContainer());

        self::assertSame(
            $container,
            $factory->setContainer($container)->getContainer(),
        );
    }

    public function testFakeDnsLookupsDelegatesToTheValidator(): void {
        (new Factory(self::translator()))->fakeDnsLookups();

        // With lookups faked, a well-formed host has DNS records (egulias
        // still rejects reserved top-level names such as .invalid).
        $validator = new Validator(
            null,
            dict['email' => 'taylor@this-domain-does-not-exist.com'],
            dict['email' => 'email:dns'],
        );
        self::assertTrue($validator->passes());
    }
}

final class FakePresenceVerifier implements PresenceVerifierInterface {
    public async function getCount(
        string $_collection,
        string $_column,
        \Illuminate\Validation\PresenceValue $_value,
        ?\HackCompat\Scalar $_excludeId = null,
        ?string $_idColumn = null,
        dict<string, string> $_extra = dict[],
    ): Awaitable<int> {
        return 0;
    }

    public async function getMultiCount(
        string $_collection,
        string $_column,
        vec<\Illuminate\Validation\PresenceValue> $_values,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Matches the interface. */
        dict<string, string> $_extra = dict[],
    ): Awaitable<int> {
        return 0;
    }
}

<<__EntryPoint>>
async function laravel_validation_validation_factory_test(): Awaitable<void> {
    await (new ValidationFactoryTest())->run();
}
