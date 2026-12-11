namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Contracts\Support\Htmlable;
use type Illuminate\Support\{Collection, Fluent, Sleep, Stringable};
use function HackCompat\View\e;

final class SupportHelpersTestCountable implements \Countable {
    public function count(): int {
        return 0;
    }
}

final class SupportHelpersTestHtml implements Htmlable {
    public function __construct(private string $html) {}

    public function toHtml(): string {
        return $this->html;
    }
}

final class SupportHelpersTestObject {
    public int $id = 1;
}

/**
 * Port of laravel/framework tests/Support/SupportHelpersTest.php.
 *
 * PHP arrays are vecs and dicts, and Laravel's ArrayAccess fixtures are
 * Fluent instances (whose offsetExists() is isset(), so a null value is
 * absent, as Laravel's Fluent reports). (object) casts become Fluent too:
 * Hack objects have no dynamic properties, so the helpers do not read
 * object properties. The anonymous countable and Htmlable fixtures are
 * named classes. \retry() is async, as Sleep is. e() is HackCompat\View\e.
 *
 * Left out, with the reasons in src/Illuminate/Support/helpers.hack:
 * testEWithInvalidCodePoints and testEDoubleEncodingAndCustomEncoder
 * (EncodedHtmlString::encodeUsing is not wired into e()), testEWithEnums
 * (Hack enums are their values), testBlankDoesntJsonSerializeModels
 * (anonymous model);
 * the value(), optional(), object_get(), literal(),
 * class_uses_recursive()/trait_uses_recursive(), append_config(), lazy()
 * and proxy() helpers, which need dynamic calls, properties or
 * reflection: testValue, testObjectGet, testObjectGetDefaultValue,
 * testObjectGetWhenKeyIsNullOrEmpty,
 * testClassUsesRecursiveShouldReturnTraitsOnParentClasses,
 * testClassUsesRecursiveAcceptsObject,
 * testClassUsesRecursiveReturnParentTraitsFirst, testTraitUsesRecursive,
 * testOptional, testOptionalWithCallback, testOptionalWithArray,
 * testOptionalReturnsObjectPropertyOrNull,
 * testOptionalDeterminesWhetherKeyIsSet, testOptionalAllowsToSetKey,
 * testOptionalAllowToUnsetKey, testOptionalIsMacroable, testAppendConfig,
 * testLiteral, testLazy, testLazyCanAcceptShortClosure,
 * testLazyThrowsExceptionWhenConstructorIsNotCalled,
 * testLazyCanAcceptHashForProperties, testLazyCanAcceptListForProperties,
 * testLazyCanAcceptSingleValueForConstructor,
 * testLazySupportsPositionAndNamedArguments,
 * testLazyThrowsWhenPositionalArgumentsComeAfterNamedArguments,
 * testLazyCanReturnInitializedObject, testLazyMustInitilizeObject,
 * testLazyCanEagerlySetProperties, testClosureOnlyLazy,
 * testClosureOnlyLazyCanAcceptShortClosure,
 * testClosureOnlyLazyThrowsExceptionWhenConstructorIsNotCalled,
 * testClosureOnlyLazyThrowsWhenNotClassSpecifiedInClosure,
 * testClosureOnlyLazyCanAcceptHashForProperties,
 * testClosureOnlyLazyCanAcceptListForProperties,
 * testClousureOnlyLazyCanAcceptSingleValueForConstructor,
 * testClosureOnlyLazySupportsPositionAndNamedArguments,
 * testClosureOnlyLazyThrowsWhenPositionalArgumentsComeAfterNamedArguments,
 * testClosureOnlyLazyCanReturnInitializedObject,
 * testClosureOnlyLazyMustInitilizeObject, testProxy,
 * testProxyCanEagerlySetProperties,
 * testProxyCanEagerlySetPropertiesAndThenAlsoSetThemOnActualObject,
 * testProxyCanAcceptShortClosure,
 * testProxyThrowsExceptionWhenObjectIsNotReturned,
 * testProxyMustNotInitilizeProxy, testClosureOnlyProxy,
 * testClosureOnlyProxyCanAcceptShortClosure,
 * testClosureOnlyProxyThrowsExceptionWhenObjectIsNotReturned,
 * testClosureOnlyProxyThrowsWhenNotClassSpecifiedInClosure,
 * testClosureOnlyProxyMustNotInitilizeProxy,
 * testProxyCanUseClosureReturnTypeForClassDetection;
 * the env() cases (Env::get() takes and returns strings and reads the
 * process environment; Laravel's (true)/(null)/quoted parsing and
 * $_SERVER lookup are not ported): testEnv, testEnvTrue, testEnvFalse,
 * testEnvEmpty, testEnvNull, testEnvDefault, testEnvEscapedString,
 * testGetFromSERVERFirst;
 * testRetryWithCarbonIntervalSleep (no Carbon;
 * a DateInterval counts whole seconds), the closure rows of testWhen
 * (lazy conditions and values), the \str() accessor rows of testStr (no
 * anonymous Str proxy), the HigherOrderTapProxy row of testTap, the
 * class-name-string and parameter variants of testThrow* (constructing an
 * exception from a class name needs reflection, and callbacks take no
 * arguments): testThrowExceptionAsStringWithMessage,
 * testThrowClosureWithParamsException,
 * testThrowClosureStringWithParamsException,
 * testThrowUnlessExceptionAsStringWithMessage, and the falsy-values row
 * of testPregReplaceArray (replacements are strings).
 */
final class SupportHelpersTest extends TestCase {
    public function testE(): void {
        $str = 'A \'quote\' is <b>bold</b>';
        self::assertSame(
            'A &#039;quote&#039; is &lt;b&gt;bold&lt;/b&gt;',
            e($str),
        );

        self::assertEquals($str, e(new SupportHelpersTestHtml($str)));
    }

    public function testEDoubleEncoding(): void {
        self::assertSame('&amp; &amp;amp; &quot;', e('& &amp; "'));
        self::assertSame('&amp; &amp; &quot;', e('& &amp; "', false));
    }

    public function testBlank(): void {
        self::assertTrue(\blank(null));
        self::assertTrue(\blank(''));
        self::assertTrue(\blank('  '));
        self::assertTrue(\blank(new Stringable('')));
        self::assertTrue(\blank(new Stringable('  ')));
        self::assertFalse(\blank(10));
        self::assertFalse(\blank(true));
        self::assertFalse(\blank(false));
        self::assertFalse(\blank(0));
        self::assertFalse(\blank(0.0));
        self::assertFalse(\blank(new Stringable(' FooBar ')));

        self::assertTrue(\blank(new SupportHelpersTestCountable()));
        self::assertTrue(\blank(vec[]));
        self::assertFalse(\blank(vec[0]));
    }

    public function testClassBasename(): void {
        self::assertSame('Baz', \class_basename('Foo\Bar\Baz'));
        self::assertSame('Baz', \class_basename('Baz'));
        // back-slash
        self::assertSame('Baz', \class_basename('\Baz'));
        self::assertSame('Baz', \class_basename('\\\\Baz\\'));
        self::assertSame('Baz', \class_basename('\Foo\Bar\Baz\\'));
        self::assertSame('Baz', \class_basename('\Foo/Bar\Baz/'));
        // forward-slash
        self::assertSame('Baz', \class_basename('/Foo/Bar/Baz/'));
        self::assertSame('Baz', \class_basename('/Foo///Bar/Baz//'));
        // accepts objects
        self::assertSame(
            'SupportHelpersTestObject',
            \class_basename(new SupportHelpersTestObject()),
        );
        // edge-cases
        self::assertSame('1', \class_basename(1));
        self::assertSame('1', \class_basename('1'));
        self::assertSame('', \class_basename(''));
        self::assertSame('', \class_basename('\\'));
        self::assertSame('', \class_basename('\\\\'));
        self::assertSame('', \class_basename('/'));
        self::assertSame('', \class_basename('///'));
        self::assertSame('..', \class_basename('\Foo\Bar\Baz\\..\\'));
    }

    public function testWhen(): void {
        self::assertSame('Hello', \when(true, 'Hello'));
        self::assertNull(\when(false, 'Hello'));
        self::assertSame('There', \when(1 === 1, 'There'));
        self::assertNull(\when(1 === 2, 'There'));
        self::assertSame('True', \when(vec[1, 2, 3, 4], 'True')); // Array
        self::assertNull(\when(vec[], 'True')); // Empty Array = Falsy
        self::assertSame('True', \when(new SupportHelpersTestObject(), 'True'));
        self::assertSame('World', \when(false, 'Hello', 'World'));
        self::assertSame('World', \when(1 === 0, 'Hello', 'World'));
        self::assertSame('World', \when('0', 'Hello', 'World'));
        self::assertSame('False', \when(vec[], 'True', 'False'));
    }

    public function testFilled(): void {
        self::assertFalse(\filled(null));
        self::assertFalse(\filled(''));
        self::assertFalse(\filled('  '));
        self::assertFalse(\filled(new Stringable('')));
        self::assertFalse(\filled(new Stringable('  ')));
        self::assertTrue(\filled(10));
        self::assertTrue(\filled(true));
        self::assertTrue(\filled(false));
        self::assertTrue(\filled(0));
        self::assertTrue(\filled(0.0));
        self::assertTrue(\filled(new Stringable(' FooBar ')));

        self::assertFalse(\filled(new SupportHelpersTestCountable()));
    }

    public function testDataHas(): void {
        $object = new Fluent(
            dict['users' => dict['name' => vec['Taylor', 'Otwell']]],
        );
        $array = vec[
            new Fluent(
                dict['users' => vec[new Fluent(dict['name' => 'Taylor'])]],
            ),
        ];
        $dottedArray = dict[
            'users' => dict['first.name' => 'Taylor', 'middle.name' => null],
        ];
        $arrayAccess = new Fluent(dict[
            'price' => 56,
            'user' => new Fluent(dict['name' => 'John']),
            'email' => null,
        ]);
        $sameKeyMultiLevel = new Fluent(
            dict['name' => 'Taylor', 'company' => dict['name' => 'Laravel']],
        );
        $plainArray = vec[1, 2, 3];

        self::assertTrue(\data_has($object, 'users.name.0'));
        self::assertTrue(\data_has($array, '0.users.0.name'));
        self::assertFalse(\data_has($array, '0.users.3'));
        self::assertTrue(\data_has($dottedArray, vec['users', 'first.name']));
        self::assertTrue(\data_has($dottedArray, vec['users', 'middle.name']));
        self::assertFalse(\data_has($dottedArray, vec['users', 'last.name']));
        self::assertTrue(\data_has($arrayAccess, 'price'));
        self::assertTrue(\data_has($arrayAccess, 'user.name'));
        self::assertFalse(\data_has($arrayAccess, 'foo'));
        self::assertFalse(\data_has($arrayAccess, 'user.foo'));
        // Fluent's offsetExists() is isset(): a null value is absent.
        self::assertFalse(\data_has($arrayAccess, 'email'));
        self::assertTrue(\data_has($sameKeyMultiLevel, 'name'));
        self::assertTrue(\data_has($sameKeyMultiLevel, 'company.name'));
        self::assertFalse(\data_has($sameKeyMultiLevel, 'foo.name'));
        self::assertTrue(\data_has($plainArray, 0));
        self::assertTrue(\data_has($plainArray, '0'));
        self::assertFalse(\data_has($plainArray, 4));
        self::assertFalse(\data_has($plainArray, '4'));
        self::assertFalse(\data_has($plainArray, ''));
        self::assertFalse(\data_has($plainArray, vec[]));
        self::assertFalse(\data_has($plainArray, null));
    }

    public function testDataGet(): void {
        $object = new Fluent(
            dict['users' => dict['name' => vec['Taylor', 'Otwell']]],
        );
        $array = vec[
            new Fluent(
                dict['users' => vec[new Fluent(dict['name' => 'Taylor'])]],
            ),
        ];
        $dottedArray = dict[
            'users' => dict['first.name' => 'Taylor', 'middle.name' => null],
        ];
        $arrayAccess = new Fluent(dict[
            'price' => 56,
            'user' => new Fluent(dict['name' => 'John']),
            'email' => null,
        ]);

        self::assertSame('Taylor', \data_get($object, 'users.name.0'));
        self::assertSame('Taylor', \data_get($array, '0.users.0.name'));
        self::assertNull(\data_get($array, '0.users.3'));
        self::assertSame(
            'Not found',
            \data_get($array, '0.users.3', 'Not found'),
        );
        self::assertSame(
            'Not found',
            \data_get($array, '0.users.3', () ==> 'Not found'),
        );
        self::assertSame(
            'Taylor',
            \data_get($dottedArray, vec['users', 'first.name']),
        );
        self::assertNull(\data_get($dottedArray, vec['users', 'middle.name']));
        self::assertSame(
            'Not found',
            \data_get($dottedArray, vec['users', 'last.name'], 'Not found'),
        );
        self::assertEquals(56, \data_get($arrayAccess, 'price'));
        self::assertSame('John', \data_get($arrayAccess, 'user.name'));
        self::assertSame('void', \data_get($arrayAccess, 'foo', 'void'));
        self::assertSame('void', \data_get($arrayAccess, 'user.foo', 'void'));
        self::assertNull(\data_get($arrayAccess, 'foo'));
        self::assertNull(\data_get($arrayAccess, 'user.foo'));
    }

    public function testDataGetWithNestedArrays(): void {
        $rows = vec[
            dict['name' => 'taylor', 'email' => 'taylorotwell@gmail.com'],
            dict['name' => 'abigail'],
            dict['name' => 'dayle'],
        ];
        $collection = new Collection($rows);

        self::assertSame(
            vec['taylor', 'abigail', 'dayle'],
            \data_get($rows, '*.name'),
        );
        self::assertSame(
            vec['taylorotwell@gmail.com', null, null],
            \data_get($rows, '*.email', 'irrelevant'),
        );

        self::assertSame(
            vec['taylor', 'abigail', 'dayle'],
            \data_get($collection, '*.name'),
        );
        self::assertSame(
            vec['taylorotwell@gmail.com', null, null],
            \data_get($collection, '*.email', 'irrelevant'),
        );

        $array = dict[
            'users' => vec[
                dict[
                    'first' => 'taylor',
                    'last' => 'otwell',
                    'email' => 'taylorotwell@gmail.com',
                ],
                dict['first' => 'abigail', 'last' => 'otwell'],
                dict['first' => 'dayle', 'last' => 'rees'],
            ],
            'posts' => null,
        ];

        self::assertSame(
            vec['taylor', 'abigail', 'dayle'],
            \data_get($array, 'users.*.first'),
        );
        self::assertSame(
            vec['taylorotwell@gmail.com', null, null],
            \data_get($array, 'users.*.email', 'irrelevant'),
        );
        self::assertSame(
            'not found',
            \data_get($array, 'posts.*.date', 'not found'),
        );
        self::assertNull(\data_get($array, 'posts.*.date'));
    }

    public function testDataGetWithDoubleNestedArraysCollapsesResult(): void {
        $array = dict[
            'posts' => vec[
                dict[
                    'comments' => vec[
                        dict['author' => 'taylor', 'likes' => 4],
                        dict['author' => 'abigail', 'likes' => 3],
                    ],
                ],
                dict[
                    'comments' => vec[
                        dict['author' => 'abigail', 'likes' => 2],
                        dict['author' => 'dayle'],
                    ],
                ],
                dict[
                    'comments' => vec[
                        dict['author' => 'dayle'],
                        dict['author' => 'taylor', 'likes' => 1],
                    ],
                ],
            ],
        ];

        self::assertSame(
            vec['taylor', 'abigail', 'abigail', 'dayle', 'dayle', 'taylor'],
            \data_get($array, 'posts.*.comments.*.author'),
        );
        self::assertSame(
            vec[4, 3, 2, null, null, 1],
            \data_get($array, 'posts.*.comments.*.likes'),
        );
        self::assertSame(
            vec[],
            \data_get($array, 'posts.*.users.*.name', 'irrelevant'),
        );
        self::assertSame(vec[], \data_get($array, 'posts.*.users.*.name'));
    }

    private static function flights(
        (function(vec<dict<string, string>>): mixed) $segments,
    ): dict<string, mixed> {
        return dict[
            'flights' => vec[
                dict[
                    'segments' => $segments(vec[
                        dict[
                            'from' => 'LHR',
                            'departure' => '9:00',
                            'to' => 'IST',
                            'arrival' => '15:00',
                        ],
                        dict[
                            'from' => 'IST',
                            'departure' => '16:00',
                            'to' => 'PKX',
                            'arrival' => '20:00',
                        ],
                    ]),
                ],
                dict[
                    'segments' => $segments(vec[
                        dict[
                            'from' => 'LGW',
                            'departure' => '8:00',
                            'to' => 'SAW',
                            'arrival' => '14:00',
                        ],
                        dict[
                            'from' => 'SAW',
                            'departure' => '15:00',
                            'to' => 'PEK',
                            'arrival' => '19:00',
                        ],
                    ]),
                ],
            ],
            'empty' => $segments(vec[]),
        ];
    }

    private static function assertFirstLast(dict<string, mixed> $array): void {
        self::assertSame(
            'LHR',
            \data_get($array, 'flights.0.segments.{first}.from'),
        );
        self::assertSame(
            'PKX',
            \data_get($array, 'flights.0.segments.{last}.to'),
        );

        self::assertSame(
            'LHR',
            \data_get($array, 'flights.{first}.segments.{first}.from'),
        );
        self::assertSame(
            'PEK',
            \data_get($array, 'flights.{last}.segments.{last}.to'),
        );
        self::assertSame(
            'PKX',
            \data_get($array, 'flights.{first}.segments.{last}.to'),
        );
        self::assertSame(
            'LGW',
            \data_get($array, 'flights.{last}.segments.{first}.from'),
        );

        self::assertSame(
            vec['LHR', 'IST'],
            \data_get($array, 'flights.{first}.segments.*.from'),
        );
        self::assertSame(
            vec['SAW', 'PEK'],
            \data_get($array, 'flights.{last}.segments.*.to'),
        );

        self::assertSame(
            vec['LHR', 'LGW'],
            \data_get($array, 'flights.*.segments.{first}.from'),
        );
        self::assertSame(
            vec['PKX', 'PEK'],
            \data_get($array, 'flights.*.segments.{last}.to'),
        );

        self::assertSame(
            'Not found',
            \data_get($array, 'empty.{first}', 'Not found'),
        );
        self::assertSame(
            'Not found',
            \data_get($array, 'empty.{last}', 'Not found'),
        );
    }

    public function testDataGetFirstLastDirectives(): void {
        self::assertFirstLast(self::flights($segments ==> $segments));
    }

    public function testDataGetFirstLastDirectivesOnArrayAccessIterable(
    ): void {
        self::assertFirstLast(
            self::flights($segments ==> new Collection($segments)),
        );
    }

    public function testDataGetFirstLastDirectivesOnKeyedArrays(): void {
        $array = dict[
            'numericKeys' => dict[2 => 'first', 0 => 'second', 1 => 'last'],
            'stringKeys' => dict[
                'one' => 'first',
                'two' => 'second',
                'three' => 'last',
            ],
        ];

        self::assertSame('second', \data_get($array, 'numericKeys.0'));
        self::assertSame('first', \data_get($array, 'numericKeys.{first}'));
        self::assertSame('last', \data_get($array, 'numericKeys.{last}'));
        self::assertSame('first', \data_get($array, 'stringKeys.{first}'));
        self::assertSame('last', \data_get($array, 'stringKeys.{last}'));
    }

    public function testDataGetEscapedSegmentKeys(): void {
        $array = dict[
            'symbols' => dict[
                '{last}' => dict['description' => 'dollar'],
                '*' => dict['description' => 'asterisk'],
                '{first}' => dict['description' => 'caret'],
            ],
        ];

        self::assertSame(
            'caret',
            \data_get($array, 'symbols.\{first}.description'),
        );
        self::assertSame(
            'dollar',
            \data_get($array, 'symbols.{first}.description'),
        );
        self::assertSame(
            'asterisk',
            \data_get($array, 'symbols.\*.description'),
        );
        self::assertSame(
            vec['dollar', 'asterisk', 'caret'],
            \data_get($array, 'symbols.*.description'),
        );
        self::assertSame(
            'dollar',
            \data_get($array, 'symbols.\{last}.description'),
        );
        self::assertSame(
            'caret',
            \data_get($array, 'symbols.{last}.description'),
        );
    }

    public function testDataGetStar(): void {
        self::assertSame(vec['bar'], \data_get(dict['foo' => 'bar'], '*'));
        self::assertSame(
            vec['bar'],
            \data_get(new Collection(dict['foo' => 'bar']), '*'),
        );
    }

    public function testDataGetNullKey(): void {
        $data = dict['foo' => 'bar'];

        self::assertSame(dict['foo' => 'bar'], \data_get($data, null));
        self::assertSame(dict['foo' => 'bar'], \data_get($data, null, '42'));
        self::assertSame(dict['foo' => 'bar'], \data_get($data, vec[null]));

        $data = dict['foo' => 'bar', 'baz' => 42];
        self::assertSame(
            dict['foo' => 'bar', 'baz' => 42],
            \data_get($data, vec[null, 'foo']),
        );
    }

    public function testDataFill(): void {
        $data = dict['foo' => 'bar'];

        self::assertSame(
            dict['foo' => 'bar', 'baz' => 'boom'],
            \data_fill(inout $data, 'baz', 'boom'),
        );
        self::assertSame(
            dict['foo' => 'bar', 'baz' => 'boom'],
            \data_fill(inout $data, 'baz', 'noop'),
        );
        self::assertSame(
            dict['foo' => dict[], 'baz' => 'boom'],
            \data_fill(inout $data, 'foo.*', 'noop'),
        );
        self::assertSame(
            dict['foo' => dict['bar' => 'kaboom'], 'baz' => 'boom'],
            \data_fill(inout $data, 'foo.bar', 'kaboom'),
        );
        self::assertSame(
            dict['foo' => dict['bar' => 'kaboom'], 'baz' => 'boom'],
            $data,
        );
    }

    public function testDataFillWithStar(): void {
        $data = dict['foo' => 'bar'];

        self::assertSame(
            dict['foo' => dict[]],
            \data_fill(inout $data, 'foo.*.bar', 'noop'),
        );

        self::assertSame(
            dict[
                'foo' => dict[],
                'bar' => vec[dict['baz' => 'original'], dict[]],
            ],
            \data_fill(
                inout $data,
                'bar',
                vec[dict['baz' => 'original'], dict[]],
            ),
        );

        self::assertSame(
            dict[
                'foo' => dict[],
                'bar' => vec[dict['baz' => 'original'], dict['baz' => 'boom']],
            ],
            \data_fill(inout $data, 'bar.*.baz', 'boom'),
        );

        self::assertSame(
            dict[
                'foo' => dict[],
                'bar' => vec[dict['baz' => 'original'], dict['baz' => 'boom']],
            ],
            \data_fill(inout $data, 'bar.*', 'noop'),
        );
        self::assertSame(
            dict[
                'foo' => dict[],
                'bar' => vec[dict['baz' => 'original'], dict['baz' => 'boom']],
            ],
            $data,
        );
    }

    private static function posts(
        vec<vec<dict<string, string>>> $comments,
    ): dict<string, mixed> {
        $posts = vec[];
        foreach ($comments as $list) {
            $posts[] = new Fluent(
                dict[
                    'comments' => \HH\Lib\Vec\map($list, $c ==> new Fluent($c)),
                ],
            );
        }
        return dict['posts' => $posts];
    }

    private static function names(
        mixed $data,
    ): vec<vec<dict<arraykey, mixed>>> {
        $result = vec[];
        $posts = (($data as dict<_, _>)['posts'] ?? null) as vec<_>;
        foreach ($posts as $post) {
            $comments = ($post as Fluent)->offsetGet('comments') as vec<_>;
            $result[] = \HH\Lib\Vec\map(
                $comments,
                $comment ==> ($comment as Fluent)->getAttributes(),
            );
        }
        return $result;
    }

    public function testDataFillWithDoubleStar(): void {
        $data = self::posts(vec[
            vec[dict['name' => 'First'], dict[]],
            vec[dict[], dict['name' => 'Second']],
        ]);

        \data_fill(inout $data, 'posts.*.comments.*.name', 'Filled');

        self::assertEquals(
            vec[
                vec[dict['name' => 'First'], dict['name' => 'Filled']],
                vec[dict['name' => 'Filled'], dict['name' => 'Second']],
            ],
            self::names($data),
        );
    }

    public function testDataSet(): void {
        $data = dict['foo' => 'bar'];

        self::assertSame(
            dict['foo' => 'bar', 'baz' => 'boom'],
            \data_set(inout $data, 'baz', 'boom'),
        );

        self::assertSame(
            dict['foo' => 'bar', 'baz' => 'kaboom'],
            \data_set(inout $data, 'baz', 'kaboom'),
        );

        self::assertSame(
            dict['foo' => dict[], 'baz' => 'kaboom'],
            \data_set(inout $data, 'foo.*', 'noop'),
        );

        self::assertSame(
            dict['foo' => dict['bar' => 'boom'], 'baz' => 'kaboom'],
            \data_set(inout $data, 'foo.bar', 'boom'),
        );

        self::assertSame(
            dict[
                'foo' => dict['bar' => 'boom'],
                'baz' => dict['bar' => 'boom'],
            ],
            \data_set(inout $data, 'baz.bar', 'boom'),
        );

        self::assertSame(
            dict[
                'foo' => dict['bar' => 'boom'],
                'baz' =>
                    dict['bar' => dict['boom' => dict['kaboom' => 'boom']]],
            ],
            \data_set(inout $data, 'baz.bar.boom.kaboom', 'boom'),
        );
        self::assertSame(
            dict[
                'foo' => dict['bar' => 'boom'],
                'baz' =>
                    dict['bar' => dict['boom' => dict['kaboom' => 'boom']]],
            ],
            $data,
        );
    }

    public function testDataSetWithStar(): void {
        $data = dict['foo' => 'bar'];

        self::assertSame(
            dict['foo' => dict[]],
            \data_set(inout $data, 'foo.*.bar', 'noop'),
        );

        self::assertSame(
            dict[
                'foo' => dict[],
                'bar' => vec[dict['baz' => 'original'], dict[]],
            ],
            \data_set(
                inout $data,
                'bar',
                vec[dict['baz' => 'original'], dict[]],
            ),
        );

        self::assertSame(
            dict[
                'foo' => dict[],
                'bar' => vec[dict['baz' => 'boom'], dict['baz' => 'boom']],
            ],
            \data_set(inout $data, 'bar.*.baz', 'boom'),
        );

        self::assertSame(
            dict['foo' => dict[], 'bar' => vec['overwritten', 'overwritten']],
            \data_set(inout $data, 'bar.*', 'overwritten'),
        );
        self::assertSame(
            dict['foo' => dict[], 'bar' => vec['overwritten', 'overwritten']],
            $data,
        );
    }

    public function testDataSetWithDoubleStar(): void {
        $data = self::posts(vec[
            vec[dict['name' => 'First'], dict[]],
            vec[dict[], dict['name' => 'Second']],
        ]);

        \data_set(inout $data, 'posts.*.comments.*.name', 'Filled');

        self::assertEquals(
            vec[
                vec[dict['name' => 'Filled'], dict['name' => 'Filled']],
                vec[dict['name' => 'Filled'], dict['name' => 'Filled']],
            ],
            self::names($data),
        );
    }

    public function testDataRemove(): void {
        $data = dict['foo' => 'bar', 'hello' => 'world'];

        self::assertSame(
            dict['hello' => 'world'],
            \data_forget(inout $data, 'foo'),
        );
        self::assertSame(dict['hello' => 'world'], $data);

        $data = dict['foo' => 'bar', 'hello' => 'world'];

        self::assertSame(
            dict['foo' => 'bar', 'hello' => 'world'],
            \data_forget(inout $data, 'nothing'),
        );
        self::assertSame(dict['foo' => 'bar', 'hello' => 'world'], $data);

        $data = dict[
            'one' =>
                dict['two' => dict['three' => 'hello', 'four' => vec['five']]],
        ];

        self::assertSame(
            dict['one' => dict['two' => dict['four' => vec['five']]]],
            \data_forget(inout $data, 'one.two.three'),
        );
        self::assertSame(
            dict['one' => dict['two' => dict['four' => vec['five']]]],
            $data,
        );
    }

    public function testDataRemoveWithStar(): void {
        $data = dict[
            'article' => dict[
                'title' => 'Foo',
                'comments' => vec[
                    dict['comment' => 'foo', 'name' => 'First'],
                    dict['comment' => 'bar', 'name' => 'Second'],
                ],
            ],
        ];

        self::assertSame(
            dict[
                'article' => dict[
                    'title' => 'Foo',
                    'comments' => vec[
                        dict['comment' => 'foo'],
                        dict['comment' => 'bar'],
                    ],
                ],
            ],
            \data_forget(inout $data, 'article.comments.*.name'),
        );
        self::assertSame(
            dict[
                'article' => dict[
                    'title' => 'Foo',
                    'comments' => vec[
                        dict['comment' => 'foo'],
                        dict['comment' => 'bar'],
                    ],
                ],
            ],
            $data,
        );
    }

    public function testDataRemoveWithDoubleStar(): void {
        $data = self::posts(vec[
            vec[
                dict['name' => 'First', 'comment' => 'foo'],
                dict['name' => 'Second', 'comment' => 'bar'],
            ],
            vec[
                dict['name' => 'Third', 'comment' => 'hello'],
                dict['name' => 'Fourth', 'comment' => 'world'],
            ],
        ]);

        \data_forget(inout $data, 'posts.*.comments.*.name');

        self::assertEquals(
            vec[
                vec[dict['comment' => 'foo'], dict['comment' => 'bar']],
                vec[dict['comment' => 'hello'], dict['comment' => 'world']],
            ],
            self::names($data),
        );
    }

    public function testHead(): void {
        self::assertSame('a', \head(vec['a', 'b', 'c']));
    }

    public function testLast(): void {
        self::assertSame('c', \last(vec['a', 'b', 'c']));
    }

    public function testStr(): void {
        $stringable = \str('string-value');

        self::assertInstanceOf(Stringable::class, $stringable);
        self::assertSame('string-value', $stringable->toString());

        $stringable = \str(null);
        self::assertInstanceOf(Stringable::class, $stringable);
        self::assertTrue($stringable->isEmpty());
    }

    public function testTap(): void {
        $object = new SupportHelpersTestObject();
        self::assertEquals(
            2,
            \tap($object, ($object) ==> {
                $object->id = 2;
            })->id,
        );

        $collection = new Collection(dict[]);
        self::assertSame($collection, \tap($collection));
    }

    public function testThrow(): void {
        self::assertThrows(
            \LogicException::class,
            () ==> \throw_if(true, new \LogicException()),
        );
    }

    public function testThrowDefaultException(): void {
        self::assertThrows(\RuntimeException::class, () ==> \throw_if(true));
    }

    public function testThrowExceptionWithMessage(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> \throw_if(true, 'test'),
            'test',
        );
    }

    public function testThrowClosureException(): void {
        self::assertThrows(
            \Exception::class,
            () ==> \throw_if(true, () ==> new \Exception('test')),
            'test',
        );
    }

    public function testThrowUnless(): void {
        self::assertThrows(
            \LogicException::class,
            () ==> \throw_unless(false, new \LogicException()),
        );
    }

    public function testThrowUnlessDefaultException(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> \throw_unless(false),
        );
    }

    public function testThrowUnlessExceptionWithMessage(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> \throw_unless(false, 'test'),
            'test',
        );
    }

    public function testThrowReturnIfNotThrown(): void {
        self::assertSame('foo', \throw_unless('foo', new \RuntimeException()));
    }

    public function testThrowWithString(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> \throw_if(true, 'Test Message'),
            'Test Message',
        );
    }

    public async function testRetry(): Awaitable<void> {
        Sleep::fake();

        $attempts = await \retry(
            2,
            async $attempts ==> {
                if ($attempts > 1) return $attempts;
                throw new \RuntimeException();
            },
            100,
        );

        // Make sure we made two attempts
        self::assertEquals(2, $attempts);

        // Make sure we waited 100ms for the first attempt
        Sleep::assertSleptTimes(1);

        Sleep::assertSequence(vec[Sleep::usleep(100000)]);
    }

    public async function testRetryWithPassingSleepCallback(): Awaitable<void> {
        Sleep::fake();

        $attempts = await \retry(
            3,
            async $attempts ==> {
                if ($attempts > 2) return $attempts;
                throw new \RuntimeException();
            },
            ($attempt, $exception) ==> {
                self::assertInstanceOf(\RuntimeException::class, $exception);
                return $attempt * 100;
            },
        );

        // Make sure we made three attempts
        self::assertEquals(3, $attempts);

        // Make sure we waited 300ms for the first two attempts
        Sleep::assertSleptTimes(2);

        Sleep::assertSequence(
            vec[Sleep::usleep(100000), Sleep::usleep(200000)],
        );
    }

    public async function testRetryWithPassingWhenCallback(): Awaitable<void> {
        Sleep::fake();

        $attempts = await \retry(
            2,
            async $attempts ==> {
                if ($attempts > 1) return $attempts;
                throw new \RuntimeException();
            },
            100,
            $_ ==> true,
        );

        // Make sure we made two attempts
        self::assertEquals(2, $attempts);

        // Make sure we waited 100ms for the first attempt
        Sleep::assertSleptTimes(1);

        Sleep::assertSequence(vec[Sleep::usleep(100000)]);
    }

    public async function testRetryWithFailingWhenCallback(): Awaitable<void> {
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> \retry(
                2,
                async $attempts ==> {
                    if ($attempts > 1) return $attempts;
                    throw new \RuntimeException();
                },
                100,
                $_ ==> false,
            ),
        );
    }

    public async function testRetryWithBackoff(): Awaitable<void> {
        Sleep::fake();

        $attempts = await \retry(
            vec[50, 100, 200],
            async $attempts ==> {
                if ($attempts > 3) return $attempts;
                throw new \RuntimeException();
            },
        );

        // Make sure we made four attempts
        self::assertEquals(4, $attempts);

        Sleep::assertSleptTimes(3);

        Sleep::assertSequence(vec[
            Sleep::usleep(50000),
            Sleep::usleep(100000),
            Sleep::usleep(200000),
        ]);
    }

    public async function testRetryWithAThrowableBase(): Awaitable<void> {
        Sleep::fake();

        $attempts = await \retry(
            2,
            async $attempts ==> {
                if ($attempts > 1) return $attempts;
                throw new \Error('This is an error');
            },
            100,
        );

        // Make sure we made two attempts
        self::assertEquals(2, $attempts);

        // Make sure we waited 100ms for the first attempt
        Sleep::assertSleptTimes(1);

        Sleep::assertSequence(vec[Sleep::usleep(100000)]);
    }

    public function testTransform(): void {
        self::assertEquals(10, \transform(5, $value ==> $value * 2));

        self::assertNull(\transform(null, $_ ==> 10));
    }

    public function testTransformDefaultWhenBlank(): void {
        self::assertSame('baz', \transform(null, $_ ==> 'bar', 'baz'));
        self::assertSame('baz', \transform('', $_ ==> 'bar', 'baz'));
    }

    public function testWith(): void {
        self::assertEquals(10, \with(10));

        self::assertEquals(10, \with(5, $five ==> $five + 5));
    }

    public function providesPregReplaceArrayData(
    ): vec<(string, vec<string>, string, string)> {
        return vec[
            tuple(
                '/:[a-z_]+/',
                vec['8:30', '9:00'],
                'The event will take place between :start and :end',
                'The event will take place between 8:30 and 9:00',
            ),
            tuple('/%s/', vec['Taylor'], 'Hi, %s', 'Hi, Taylor'),
            tuple(
                '/%s/',
                vec['Taylor', 'Otwell'],
                'Hi, %s %s',
                'Hi, Taylor Otwell',
            ),
            tuple('/%s/', vec[], 'Hi, %s %s', 'Hi,  '),
            tuple('/%s/', vec['a', 'b', 'c'], 'Hi', 'Hi'),
            tuple('//', vec[], '', ''),
            tuple('/%s/', vec['a'], '', ''),
            tuple('/%s/', vec['A', 'B'], '%s %s', 'A B'),
        ];
    }

    <<DataProvider('providesPregReplaceArrayData')>>
    public function testPregReplaceArray(
        string $pattern,
        vec<string> $replacements,
        string $subject,
        string $expectedOutput,
    ): void {
        self::assertSame(
            $expectedOutput,
            \preg_replace_array($pattern, $replacements, $subject),
        );
    }

    // Writes $lines to a temporary environment file, runs $write on its
    // path and returns the file's contents.
    private static function writeEnv(
        vec<string> $lines,
        (function(string): void) $write,
    ): string {
        $path =
            \sys_get_temp_dir().'/env-test-file-'.\bin2hex(\random_bytes(4));
        \file_put_contents($path, self::eol($lines));
        try {
            $write($path);
            return (string)\file_get_contents($path);
        } finally {
            \unlink($path);
        }
    }

    private static function eol(vec<string> $lines): string {
        return \HH\Lib\Str\join($lines, \PHP_EOL);
    }

    private static function envLines(string ...$extra): vec<string> {
        return \HH\Lib\Vec\concat(
            vec[
                'APP_NAME=Laravel',
                'APP_ENV=local',
                'APP_KEY=base64:randomkey',
                'APP_DEBUG=true',
                'APP_URL=http://localhost',
            ],
            vec($extra),
        );
    }

    // Values are strings, so DB_PORT is written from '3306'.
    public function testWriteArrayOfEnvVariablesToFile(): void {
        $contents = self::writeEnv(
            self::envLines('', 'DB_CONNECTION=mysql', 'DB_HOST='),
            $path ==> \Illuminate\Support\Env::writeVariables(
                dict[
                    'APP_VIBE' => 'chill',
                    'DB_HOST' => '127:0:0:1',
                    'DB_PORT' => '3306',
                    'BRAND_NEW_PREFIX' => 'fresh value',
                ],
                $path,
            ),
        );
        self::assertSame(
            self::eol(self::envLines(
                'APP_VIBE=chill',
                '',
                'DB_CONNECTION=mysql',
                'DB_HOST="127:0:0:1"',
                'DB_PORT=3306',
                '',
                'BRAND_NEW_PREFIX="fresh value"',
            )),
            $contents,
        );
    }

    public function testWriteArrayOfEnvVariablesToFileAndOverwrite(): void {
        $contents = self::writeEnv(
            self::envLines('', 'DB_CONNECTION=mysql', 'DB_HOST='),
            $path ==> \Illuminate\Support\Env::writeVariables(
                dict[
                    'APP_VIBE' => 'chill',
                    'DB_HOST' => '127:0:0:1',
                    'DB_CONNECTION' => 'sqlite',
                ],
                $path,
                true,
            ),
        );
        self::assertSame(
            self::eol(self::envLines(
                'APP_VIBE=chill',
                '',
                'DB_CONNECTION=sqlite',
                'DB_HOST="127:0:0:1"',
            )),
            $contents,
        );
    }

    public function testWillNotOverwriteArrayOfVariables(): void {
        $contents = self::writeEnv(
            self::envLines(
                'APP_VIBE=odd',
                '',
                'DB_CONNECTION=mysql',
                'DB_HOST=',
            ),
            $path ==> \Illuminate\Support\Env::writeVariables(
                dict['APP_VIBE' => 'chill', 'DB_HOST' => '127:0:0:1'],
                $path,
            ),
        );
        self::assertSame(
            self::eol(self::envLines(
                'APP_VIBE=odd',
                '',
                'DB_CONNECTION=mysql',
                'DB_HOST="127:0:0:1"',
            )),
            $contents,
        );
    }

    public function testWriteVariableToFile(): void {
        $contents = self::writeEnv(
            self::envLines('', 'DB_CONNECTION=mysql', 'DB_HOST='),
            $path ==> \Illuminate\Support\Env::writeVariable(
                'APP_VIBE',
                'chill',
                $path,
            ),
        );
        self::assertSame(
            self::eol(self::envLines(
                'APP_VIBE=chill',
                '',
                'DB_CONNECTION=mysql',
                'DB_HOST=',
            )),
            $contents,
        );
    }

    public function testWillNotOverwriteVariable(): void {
        $lines = self::envLines(
            'APP_VIBE=odd',
            '',
            'DB_CONNECTION=mysql',
            'DB_HOST=',
        );
        $contents = self::writeEnv(
            $lines,
            $path ==> \Illuminate\Support\Env::writeVariable(
                'APP_VIBE',
                'chill',
                $path,
            ),
        );
        self::assertSame(self::eol($lines), $contents);
    }

    public function testWriteVariableToFileAndOverwrite(): void {
        $contents = self::writeEnv(
            self::envLines(
                'APP_VIBE=odd',
                '',
                'DB_CONNECTION=mysql',
                'DB_HOST=',
            ),
            $path ==> \Illuminate\Support\Env::writeVariable(
                'APP_VIBE',
                'chill',
                $path,
                true,
            ),
        );
        self::assertSame(
            self::eol(self::envLines(
                'APP_VIBE=chill',
                '',
                'DB_CONNECTION=mysql',
                'DB_HOST=',
            )),
            $contents,
        );
    }

    public function testWriteVariableQuotesValuesWithSpecialCharacters(): void {
        $contents = self::writeEnv(
            vec['APP_NAME=Laravel', ''],
            $path ==> {
                \Illuminate\Support\Env::writeVariable(
                    'APP_BRACKET',
                    'pass[word',
                    $path,
                );
                \Illuminate\Support\Env::writeVariable(
                    'APP_CARET',
                    'foo^bar',
                    $path,
                );
                \Illuminate\Support\Env::writeVariable(
                    'APP_BACKTICK',
                    'foo`bar',
                    $path,
                );
            },
        );
        self::assertStringContainsString('APP_BRACKET="pass[word"', $contents);
        self::assertStringContainsString('APP_CARET="foo^bar"', $contents);
        self::assertStringContainsString('APP_BACKTICK="foo`bar"', $contents);
    }

    public function testWillThrowAnExceptionIfFileIsMissingWhenTryingToWriteVariables(
    ): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> \Illuminate\Support\Env::writeVariables(
                dict['APP_VIBE' => 'chill', 'DB_HOST' => '127:0:0:1'],
                'missing-file',
            ),
            'The file [missing-file] does not exist.',
        );
    }

    public function testRequiredEnvVariableThrowsAnExceptionWhenNotFound(
    ): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==>
                \Illuminate\Support\Env::getOrFail('required-does-not-exist'),
            '[required-does-not-exist] has no value',
        );
    }

    // Env reads the process environment rather than $_SERVER.
    public function testRequiredEnvReturnsValue(): void {
        \putenv('required-exists=some-value');
        try {
            self::assertSame(
                'some-value',
                \Illuminate\Support\Env::getOrFail('required-exists'),
            );
        } finally {
            \putenv('required-exists');
        }
    }

}

<<__EntryPoint>>
async function laravel_support_helpers_test(): Awaitable<void> {
    await (new SupportHelpersTest())->run();
}
