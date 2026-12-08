namespace Hacklar\Test\Laravel\Testing\Fluent;

use type Hacklar\Test\Laravel\TestCase;
use type Hacklar\Test\Laravel\Testing\Fixtures\{
    ArrayableStubObject,
    BackedEnum,
};
use type HackCompat\Testing\AssertionFailedError;
use type HH\Lib\Ref;
use type Illuminate\Support\Collection;
use type Illuminate\Testing\Fluent\AssertableJson;

/**
 * Port of laravel/framework tests/Testing/Fluent/AssertTest.php.
 *
 * Hack-forced differences: expectExceptionObject() becomes
 * expectFailure(), which checks that the AssertionFailedError message
 * contains the expected one, as PHPUnit does. Scope and value closures
 * are typed lambdas; array values reach where() closures as Collections,
 * so the lambdas cast them. Hack enums are their values, so the
 * BackedEnum cases are passed directly. Closures that set $called use a
 * Ref. JSON lists are vecs and objects dicts.
 *
 * Left out:
 * - testAssertHasFailsWhenSecondArgumentUnsupportedType and
 *   testScopeShorthandFailsWhenSecondArgumentUnsupportedType: a string
 *   length is a type error, not a runtime TypeError.
 * - testMacroable: Macroable is not ported (no runtime magic).
 */
final class AssertTest extends TestCase {
    private static function expectFailure(
        string $message,
        (function(): mixed) $callback,
    ): void {
        try {
            $callback();
        } catch (AssertionFailedError $error) {
            self::assertStringContainsString($message, $error->getMessage());
            return;
        }
        self::fail(
            'Failed asserting that exception of type '.
            nameof AssertionFailedError.
            ' is thrown.',
        );
    }

    public function testAssertHas(): void {
        $assert = AssertableJson::fromArray(dict[
            'prop' => 'value',
        ]);

        $assert->has('prop');
    }

    public function testAssertHasFailsWhenPropMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [prop] does not exist.',
            () ==> {

                $assert->has('prop');
            },
        );
    }

    public function testAssertHasNestedProp(): void {
        $assert = AssertableJson::fromArray(dict[
            'example' => dict[
                'nested' => 'nested-value',
            ],
        ]);

        $assert->has('example.nested');
    }

    public function testAssertHasFailsWhenNestedPropMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'example' => dict[
                'nested' => 'nested-value',
            ],
        ]);

        self::expectFailure(
            'Property [example.another] does not exist.',
            () ==> {

                $assert->has('example.another');
            },
        );
    }

    public function testAssertHasCountItemsInProp(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        $assert->has('bar', 2);
    }

    public function testAssertHasCountFailsWhenAmountOfItemsDoesNotMatch(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        self::expectFailure(
            'Property [bar] does not have the expected size.',
            () ==> {

                $assert->has('bar', 1);
            },
        );
    }

    public function testAssertHasCountFailsWhenPropMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        self::expectFailure(
            'Property [baz] does not exist.',
            () ==> {

                $assert->has('baz', 1);
            },
        );
    }

    public function testAssertHasOnlyCounts(): void {
        $assert = AssertableJson::fromArray(vec[
            'foo',
            'bar',
            'baz',
        ]);

        $assert->has(3);
    }

    public function testAssertHasOnlyCountFails(): void {
        $assert = AssertableJson::fromArray(vec[
            'foo',
            'bar',
            'baz',
        ]);

        self::expectFailure(
            'Root level does not have the expected size.',
            () ==> {

                $assert->has(2);
            },
        );
    }

    public function testAssertHasOnlyCountFailsScoped(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        self::expectFailure(
            'Property [bar] does not have the expected size.',
            () ==> {

                $assert->has('bar', ($bar) ==> {
                    $bar->has(3);
                });
            },
        );
    }

    public function testAssertHasWithWhereNotDoesNotFail(): void {
        $assert = AssertableJson::fromArray(dict[
            'data' => vec[
                dict[
                    'id' => 1,
                    'name' => 'Taylor',
                ],
                dict[
                    'id' => 2,
                    'name' => 'Nuno',
                ],
            ],
        ]);

        $assert->has('data', ($bar) ==> {
            $bar->has(2)
                ->each(($json) ==> $json->whereNot('id', 3)->etc());
        });
    }

    public function testAssertHasWithWhereNotFails(): void {
        $assert = AssertableJson::fromArray(dict[
            'data' => vec[
                dict[
                    'id' => 1,
                    'name' => 'Taylor',
                ],
                dict[
                    'id' => 2,
                    'name' => 'Mateus',
                ],
            ],
        ]);

        self::expectFailure(
            'Property [data.1.id] contains a value that should be missing: [id, 2]',
            () ==> {

                $assert->has('data', ($bar) ==> {
                    $bar->has(2)
                        ->each(($json) ==> $json->whereNot('id', 2)->etc());
                });
            },
        );
    }

    public function testAssertHasWithWhereNotDoesNotFailClosure(): void {
        $assert = AssertableJson::fromArray(dict[
            'data' => vec[
                dict[
                    'id' => 1,
                    'name' => 'Taylor',
                ],
                dict[
                    'id' => 2,
                    'name' => 'Mateus',
                ],
            ],
        ]);

        $assert->has('data', ($bar) ==> {
            $bar->has(2)
                ->each(
                    ($json) ==>
                        $json->whereNot('id', ($value) ==> $value === 3)->etc(),
                );
        });
    }

    public function testAssertHasWithWhereNotFailsClosure(): void {
        $assert = AssertableJson::fromArray(dict[
            'data' => vec[
                dict[
                    'id' => 1,
                    'name' => 'Taylor',
                ],
                dict[
                    'id' => 2,
                    'name' => 'Mateus',
                ],
            ],
        ]);

        self::expectFailure(
            'Property [data.1.id] was marked as invalid using a closure.',
            () ==> {

                $assert->has('data', ($bar) ==> {
                    $bar->has(2)
                        ->each(
                            ($json) ==> $json
                                ->whereNot('id', ($value) ==> $value === 2)
                                ->etc(),
                        );
                });
            },
        );
    }

    public function testAssertCount(): void {
        $assert = AssertableJson::fromArray(vec[
            'foo',
            'bar',
            'baz',
        ]);

        $assert->count(3);
    }

    public function testAssertCountFails(): void {
        $assert = AssertableJson::fromArray(vec[
            'foo',
            'bar',
            'baz',
        ]);

        self::expectFailure(
            'Root level does not have the expected size.',
            () ==> {

                $assert->count(2);
            },
        );
    }

    public function testAssertCountFailsScoped(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        self::expectFailure(
            'Property [bar] does not have the expected size.',
            () ==> {

                $assert->has('bar', ($bar) ==> {
                    $bar->count(3);
                });
            },
        );
    }

    public function testAssertBetween(): void {
        $assert = AssertableJson::fromArray(vec[
            'foo',
            'bar',
            'baz',
        ]);

        $assert->countBetween(1, 3);
    }

    public function testAssertBetweenFails(): void {
        $assert = AssertableJson::fromArray(vec[
            'foo',
            'bar',
            'baz',
        ]);

        self::expectFailure(
            'Root level size is not less than or equal to [2].',
            () ==> {

                $assert->countBetween(1, 2);
            },
        );
    }

    public function testAssertBetweenLowestValueFails(): void {
        $assert = AssertableJson::fromArray(vec[
            'foo',
            'bar',
            'baz',
        ]);

        self::expectFailure(
            'Root level size is not greater than or equal to [4].',
            () ==> {

                $assert->countBetween(4, 3);
            },
        );
    }

    public function testAssertBetweenFailsScoped(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
                'foo' => 'value',
            ],
        ]);

        self::expectFailure(
            'Property [bar] size is not less than or equal to [2].',
            () ==> {

                $assert->has('bar', (AssertableJson $bar) ==> {
                    $bar->countBetween(1, 2);
                });
            },
        );
    }

    public function testAssertMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => dict[
                'bar' => true,
            ],
        ]);

        $assert->missing('foo.baz');
    }

    public function testAssertMissingFailsWhenPropExists(): void {
        $assert = AssertableJson::fromArray(dict[
            'prop' => 'value',
            'foo' => dict[
                'bar' => true,
            ],
        ]);

        self::expectFailure(
            'Property [foo.bar] was found while it was expected to be missing.',
            () ==> {

                $assert->missing('foo.bar');
            },
        );
    }

    public function testAssertMissingAll(): void {
        $assert = AssertableJson::fromArray(dict[
            'baz' => 'foo',
        ]);

        $assert->missingAll(vec[
            'foo',
            'bar',
        ]);
    }

    public function testAssertMissingAllFailsWhenAtLeastOnePropExists(): void {
        $assert = AssertableJson::fromArray(dict[
            'baz' => 'foo',
        ]);

        self::expectFailure(
            'Property [baz] was found while it was expected to be missing.',
            () ==> {

                $assert->missingAll(vec[
                    'bar',
                    'baz',
                ]);
            },
        );
    }

    public function testAssertMissingAllAcceptsMultipleArgumentsInsteadOfArray(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'baz' => 'foo',
        ]);

        $assert->missingAll('foo', 'bar');

        self::expectFailure(
            'Property [baz] was found while it was expected to be missing.',
            () ==> {

                $assert->missingAll('bar', 'baz');
            },
        );
    }

    public function testAssertWhereMatchesValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        $assert->where('bar', 'value');
    }

    public function testAssertWhereFailsWhenDoesNotMatchValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [bar] does not match the expected value.',
            () ==> {

                $assert->where('bar', 'invalid');
            },
        );
    }

    public function testAssertWhereFailsWhenMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [baz] does not exist.',
            () ==> {

                $assert->where('baz', 'invalid');
            },
        );
    }

    public function testAssertWhereFailsWhenMatchingLoosely(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 1,
        ]);

        self::expectFailure(
            'Property [bar] does not match the expected value.',
            () ==> {

                $assert->where('bar', true);
            },
        );
    }

    public function testAssertWhereUsingClosure(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'baz',
        ]);

        $assert->where('bar', ($value) ==> {
            return $value === 'baz';
        });
    }

    public function testAssertWhereFailsWhenDoesNotMatchValueUsingClosure(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'baz',
        ]);

        self::expectFailure(
            'Property [bar] was marked as invalid using a closure.',
            () ==> {

                $assert->where('bar', ($value) ==> {
                    return $value === 'invalid';
                });
            },
        );
    }

    public function testAssertWhereClosureArrayValuesAreAutomaticallyCastedToCollections(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'foo',
                'example' => 'value',
            ],
        ]);

        $assert->where('bar', ($value) ==> {
            self::assertInstanceOf(Collection::class, $value);

            return ($value as Collection<_, _>)->count() === 2;
        });
    }

    public function testAssertWhereMatchesValueUsingArrayable(): void {
        $stub = ArrayableStubObject::make(dict['foo' => 'bar']);

        $assert = AssertableJson::fromArray(dict[
            'bar' => $stub->toArray(),
        ]);

        $assert->where('bar', $stub);
    }

    public function testAssertWhereMatchesValueUsingArrayableWhenSortedDifferently(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'data' => dict[
                'status' => 200,
                'user' => dict[
                    'id' => 1,
                    'name' => 'Taylor',
                ],
            ],
        ]);

        $assert->where('data', dict[
            'user' => dict[
                'name' => 'Taylor',
                'id' => 1,
            ],
            'status' => 200,
        ]);
    }

    public function testAssertWhereFailsWhenDoesNotMatchValueUsingArrayable(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict['id' => 1, 'name' => 'Example'],
            'baz' => dict[
                'id' => 1,
                'name' => 'Taylor Otwell',
                'email' => 'taylor@laravel.com',
                'email_verified_at' => '2021-01-22T10:34:42.000000Z',
                'created_at' => '2021-01-22T10:34:42.000000Z',
                'updated_at' => '2021-01-22T10:34:42.000000Z',
            ],
        ]);

        $assert
            ->where(
                'bar',
                ArrayableStubObject::make(dict['name' => 'Example', 'id' => 1]),
            )
            ->where('baz', dict[
                'name' => 'Taylor Otwell',
                'email' => 'taylor@laravel.com',
                'id' => 1,
                'email_verified_at' => '2021-01-22T10:34:42.000000Z',
                'updated_at' => '2021-01-22T10:34:42.000000Z',
                'created_at' => '2021-01-22T10:34:42.000000Z',
            ]);
    }

    public function testAssertWhereUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => BackedEnum::test,
        ]);

        $assert->where('bar', BackedEnum::test);

        $assert = AssertableJson::fromArray(dict[
            'bar' => BackedEnum::test_empty,
        ]);

        $assert->where('bar', BackedEnum::test_empty);
    }

    public function testAssertWhereFailsUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => BackedEnum::test,
        ]);

        self::expectFailure(
            'Property [bar] does not match the expected value.',
            () ==> {

                $assert->where('bar', BackedEnum::test_empty);
            },
        );
    }

    public function testAssertWhereNullMatchesValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => null,
        ]);

        $assert->whereNull('bar');
    }

    public function testAssertWhereNullFailsWhenNotNull(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [bar] should be null.',
            () ==> {

                $assert->whereNull('bar');
            },
        );
    }

    public function testAssertWhereNullFailsWhenMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [baz] does not exist.',
            () ==> {

                $assert->whereNull('baz');
            },
        );
    }

    public function testAssertWhereNotNullMatchesValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        $assert->whereNotNull('bar');
    }

    public function testAssertWhereNotNullFailsWhenNull(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => null,
        ]);

        self::expectFailure(
            'Property [bar] should not be null.',
            () ==> {

                $assert->whereNotNull('bar');
            },
        );
    }

    public function testAssertWhereNotNullFailsWhenMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [baz] does not exist.',
            () ==> {

                $assert->whereNotNull('baz');
            },
        );
    }

    public function testAssertWhereContainsFailsWithEmptyValue(): void {
        $assert = AssertableJson::fromArray(vec[]);

        self::expectFailure(
            'Property [foo] does not contain [1].',
            () ==> {

                $assert->whereContains('foo', vec['1']);
            },
        );
    }

    public function testAssertWhereContainsFailsWithMissingValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec['bar', 'baz'],
        ]);

        self::expectFailure(
            'Property [foo] does not contain [invalid].',
            () ==> {

                $assert->whereContains('foo', vec['bar', 'baz', 'invalid']);
            },
        );
    }

    public function testAssertWhereContainsFailsWithMissingNestedValue(): void {
        $assert = AssertableJson::fromArray(vec[
            dict['id' => 1],
            dict['id' => 2],
            dict['id' => 3],
            dict['id' => 4],
        ]);

        self::expectFailure(
            'Property [id] does not contain [5].',
            () ==> {

                $assert->whereContains('id', vec[1, 2, 3, 4, 5]);
            },
        );
    }

    public function testAssertWhereContainsFailsWhenDoesNotMatchType(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[1, 2, 3, 4],
        ]);

        self::expectFailure(
            'Property [foo] does not contain [1].',
            () ==> {

                $assert->whereContains('foo', vec['1']);
            },
        );
    }

    public function testAssertWhereContainsFailsWhenDoesNotSatisfyClosure(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[1, 2, 3, 4],
        ]);

        self::expectFailure(
            'Property [foo] does not contain a value that passes the truth test within the given closure.',
            () ==> {

                $assert->whereContains('foo', vec[($actual) ==> {
                    return $actual === 5;
                }]);
            },
        );
    }

    public function testAssertWhereContainsFailsWhenHavingExpectedValueButDoesNotSatisfyClosure(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[1, 2, 3, 4],
        ]);

        self::expectFailure(
            'Property [foo] does not contain a value that passes the truth test within the given closure.',
            () ==> {

                $assert->whereContains('foo', vec[1, ($actual) ==> {
                    return $actual === 5;
                }]);
            },
        );
    }

    public function testAssertWhereContainsFailsWhenSatisfiesClosureButDoesNotHaveExpectedValue(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[1, 2, 3, 4],
        ]);

        self::expectFailure(
            'Property [foo] does not contain [5].',
            () ==> {

                $assert->whereContains('foo', vec[5, ($actual) ==> {
                    return $actual === 1;
                }]);
            },
        );
    }

    public function testAssertWhereContainsWithNestedValue(): void {
        $assert = AssertableJson::fromArray(vec[
            dict['id' => 1],
            dict['id' => 2],
            dict['id' => 3],
            dict['id' => 4],
        ]);

        $assert->whereContains('id', 1);
        $assert->whereContains('id', vec[1, 2, 3, 4]);
        $assert->whereContains('id', vec[4, 3, 2, 1]);
    }

    public function testAssertWhereContainsWithMatchingType(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[1, 2, 3, 4],
        ]);

        $assert->whereContains('foo', 1);
        $assert->whereContains('foo', vec[1]);
    }

    public function testAssertWhereContainsWithNullValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => null,
        ]);

        $assert->whereContains('foo', null);
        $assert->whereContains('foo', vec[null]);
    }

    public function testAssertWhereContainsWithOutOfOrderMatchingType(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[4, 1, 7, 3],
        ]);

        $assert->whereContains('foo', vec[1, 7, 4, 3]);
    }

    public function testAssertWhereContainsWithOutOfOrderNestedMatchingType(
    ): void {
        $assert = AssertableJson::fromArray(vec[
            dict['bar' => 5],
            dict['baz' => 4],
            dict['zal' => 8],
        ]);

        $assert->whereContains('baz', 4);
    }

    public function testAssertWhereContainsWithClosure(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[1, 2, 3, 4],
        ]);

        $assert->whereContains('foo', ($actual) ==> {
            return ($actual as int) % 3 === 0;
        });
    }

    public function testAssertWhereContainsWithNestedClosure(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 1,
            'bar' => 2,
            'baz' => 3,
        ]);

        $assert->whereContains('baz', ($actual) ==> {
            return ($actual as int) % 3 === 0;
        });
    }

    public function testAssertWhereContainsWithMultipleClosure(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[1, 2, 3, 4],
        ]);

        $assert->whereContains('foo', vec[
            (mixed $actual): bool ==> {
                return ($actual as int) % 3 === 0;
            },
            (mixed $actual): bool ==> {
                return ($actual as int) % 2 === 0;
            },
        ]);
    }

    public function testAssertWhereContainsWithNullExpectation(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 1,
        ]);

        $assert->whereContains('foo', null);
    }

    public function testAssertWhereContainsUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[BackedEnum::test],
        ]);

        $assert->whereContains('bar', BackedEnum::test);

        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[BackedEnum::test_empty],
        ]);

        $assert->whereContains('bar', BackedEnum::test_empty);
    }

    public function testAssertWhereContainsFailsUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[BackedEnum::test_empty],
        ]);

        self::expectFailure(
            'Property [bar] does not contain [test].',
            () ==> {

                $assert->whereContains('bar', BackedEnum::test);
            },
        );
    }

    public function testAssertNestedWhereMatchesValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'example' => dict[
                'nested' => 'nested-value',
            ],
        ]);

        $assert->where('example.nested', 'nested-value');
    }

    public function testAssertNestedWhereFailsWhenDoesNotMatchValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'example' => dict[
                'nested' => 'nested-value',
            ],
        ]);

        self::expectFailure(
            'Property [example.nested] does not match the expected value.',
            () ==> {

                $assert->where('example.nested', 'another-value');
            },
        );
    }

    public function testAssertNestedWhereUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'example' => dict[
                'nested' => BackedEnum::test,
            ],
        ]);

        $assert->where('example.nested', BackedEnum::test);
    }

    public function testAssertNestedWhereFailsUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'example' => dict[
                'nested' => BackedEnum::test_empty,
            ],
        ]);

        self::expectFailure(
            'Property [example.nested] does not match the expected value.',
            () ==> {

                $assert->where('example.nested', BackedEnum::test);
            },
        );
    }

    public function testAssertWhereDoesNotMatchValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        $assert->whereNot('bar', 'different_value');
    }

    public function testAssertWhereNotFailsWhenMatchingValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [bar] contains a value that should be missing: [bar, value]',
            () ==> {

                $assert->whereNot('bar', 'value');
            },
        );
    }

    public function testAssertWhereNotFailsWhenNotMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [baz] does not exist.',
            () ==> {

                $assert->whereNot('baz', 'value');
            },
        );
    }

    public function testAssertWhereNotUsingClosure(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'baz',
        ]);

        $assert->whereNot('bar', ($value) ==> {
            return $value === 'foo';
        });
    }

    public function testAssertWhereNotFailsWhenMatchesValueUsingClosure(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'baz',
        ]);

        self::expectFailure(
            'Property [bar] was marked as invalid using a closure.',
            () ==> {

                $assert->whereNot('bar', ($value) ==> {
                    return $value === 'baz';
                });
            },
        );
    }

    public function testAssertWhereNotUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => BackedEnum::test,
        ]);

        $assert->whereNot('bar', BackedEnum::test_empty);
    }

    public function testAssertWhereNotFailsUsingBackedEnum(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => BackedEnum::test,
        ]);

        self::expectFailure(
            'Property [bar] contains a value that should be missing: [bar, test]',
            () ==> {

                $assert->whereNot('bar', BackedEnum::test);
            },
        );
    }

    public function testScope(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        $called = new Ref(false);
        $assert->has('bar', (AssertableJson $assert) ==> {
            $called->value = true;
            $assert
                ->where('baz', 'example')
                ->where('prop', 'value');
        });

        self::assertTrue(
            $called->value,
            'The scoped query was never actually called.',
        );
    }

    public function testScopeFailsWhenPropMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        self::expectFailure(
            'Property [baz] does not exist.',
            () ==> {

                $assert->has('baz', (AssertableJson $item) ==> {
                    $item->where('baz', 'example');
                });
            },
        );
    }

    public function testScopeFailsWhenPropSingleValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => 'value',
        ]);

        self::expectFailure(
            'Property [bar] is not scopeable.',
            () ==> {

                $assert->has('bar', (AssertableJson $_item) ==> {
                    //
                });
            },
        );
    }

    public function testScopeShorthand(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[
                dict['key' => 'first'],
                dict['key' => 'second'],
            ],
        ]);

        $called = new Ref(false);
        $assert->has('bar', 2, (AssertableJson $item) ==> {
            $item->where('key', 'first');
            $called->value = true;
        });

        self::assertTrue(
            $called->value,
            'The scoped query was never actually called.',
        );
    }

    public function testScopeShorthandWithoutCount(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[
                dict['key' => 'first'],
                dict['key' => 'second'],
            ],
        ]);

        $called = new Ref(false);
        $assert->has('bar', null, (AssertableJson $item) ==> {
            $item->where('key', 'first');
            $called->value = true;
        });

        self::assertTrue(
            $called->value,
            'The scoped query was never actually called.',
        );
    }

    public function testScopeShorthandFailsWhenAssertingZeroItems(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[
                dict['key' => 'first'],
                dict['key' => 'second'],
            ],
        ]);

        self::expectFailure(
            'Property [bar] does not have the expected size.',
            () ==> {

                $assert->has('bar', 0, (AssertableJson $item) ==> {
                    $item->where('key', 'first');
                });
            },
        );
    }

    public function testScopeShorthandFailsWhenAmountOfItemsDoesNotMatch(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[
                dict['key' => 'first'],
                dict['key' => 'second'],
            ],
        ]);

        self::expectFailure(
            'Property [bar] does not have the expected size.',
            () ==> {

                $assert->has('bar', 1, (AssertableJson $item) ==> {
                    $item->where('key', 'first');
                });
            },
        );
    }

    public function testScopeShorthandFailsWhenAssertingEmptyArray(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[],
        ]);

        self::expectFailure(
            'Cannot scope directly onto the first element of property [bar] because it is empty.',
            () ==> {

                $assert->has('bar', 0, (AssertableJson $item) ==> {
                    $item->where('key', 'first');
                });
            },
        );
    }

    public function testScopeShorthandFailsWhenAssertingEmptyArrayWithoutCount(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => vec[],
        ]);

        self::expectFailure(
            'Cannot scope directly onto the first element of property [bar] because it is empty.',
            () ==> {

                $assert->has('bar', null, (AssertableJson $item) ==> {
                    $item->where('key', 'first');
                });
            },
        );
    }

    public function testFirstScope(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => dict[
                'key' => 'first',
            ],
            'bar' => dict[
                'key' => 'second',
            ],
        ]);

        $assert->first((AssertableJson $item) ==> {
            $item->where('key', 'first');
        });
    }

    public function testFirstScopeFailsWhenNoProps(): void {
        $assert = AssertableJson::fromArray(vec[]);

        self::expectFailure(
            'Cannot scope directly onto the first element of the root level because it is empty.',
            () ==> {

                $assert->first((AssertableJson $_item) ==> {
                    //
                });
            },
        );
    }

    public function testFirstNestedScopeFailsWhenNoProps(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[],
        ]);

        self::expectFailure(
            'Cannot scope directly onto the first element of property [foo] because it is empty.',
            () ==> {

                $assert->has('foo', (AssertableJson $assert) ==> {
                    $assert->first((AssertableJson $_item) ==> {
                        //
                    });
                });
            },
        );
    }

    public function testFirstScopeFailsWhenPropSingleValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
        ]);

        self::expectFailure(
            'Property [foo] is not scopeable.',
            () ==> {

                $assert->first((AssertableJson $_item) ==> {
                    //
                });
            },
        );
    }

    public function testEachScope(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => dict[
                'key' => 'first',
            ],
            'bar' => dict[
                'key' => 'second',
            ],
        ]);

        $assert->each((AssertableJson $item) ==> {
            $item->whereType('key', 'string');
        });
    }

    public function testEachScopeFailsWhenNoProps(): void {
        $assert = AssertableJson::fromArray(vec[]);

        self::expectFailure(
            'Cannot scope directly onto each element of the root level because it is empty.',
            () ==> {

                $assert->each((AssertableJson $_item) ==> {
                    //
                });
            },
        );
    }

    public function testEachNestedScopeFailsWhenNoProps(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec[],
        ]);

        self::expectFailure(
            'Cannot scope directly onto each element of property [foo] because it is empty.',
            () ==> {

                $assert->has('foo', (AssertableJson $assert) ==> {
                    $assert->each((AssertableJson $_item) ==> {
                        //
                    });
                });
            },
        );
    }

    public function testEachScopeFailsWhenPropSingleValue(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
        ]);

        self::expectFailure(
            'Property [foo] is not scopeable.',
            () ==> {

                $assert->each((AssertableJson $_item) ==> {
                    //
                });
            },
        );
    }

    public function testFailsWhenNotInteractingWithAllPropsInScope(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        self::expectFailure(
            'Unexpected properties were found in scope [bar].',
            () ==> {

                $assert->has('bar', (AssertableJson $item) ==> {
                    $item->where('baz', 'example');
                });
            },
        );
    }

    public function testDisableInteractionCheckForCurrentScope(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        $assert->has('bar', (AssertableJson $item) ==> {
            $item->etc();
        });
    }

    public function testCannotDisableInteractionCheckForDifferentScopes(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => dict[
                    'foo' => 'bar',
                    'example' => 'value',
                ],
                'prop' => 'value',
            ],
        ]);

        self::expectFailure(
            'Unexpected properties were found in scope [bar.baz].',
            () ==> {

                $assert->has('bar', (AssertableJson $item) ==> {
                    $item
                        ->etc()
                        ->has('baz', (AssertableJson $_item) ==> {
                            //
                        });
                });
            },
        );
    }

    public function testTopLevelPropInteractionDisabledByDefault(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
            'bar' => 'baz',
        ]);

        $assert->has('foo');
    }

    public function testTopLevelInteractionEnabledWhenInteractedFlagSet(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
            'bar' => 'baz',
        ]);

        self::expectFailure(
            'Unexpected properties were found on the root level.',
            () ==> {

                $assert
                    ->has('foo')
                    ->interacted();
            },
        );
    }

    public function testAssertWhereAllMatchesValues(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => dict[
                'bar' => 'value',
                'example' => dict['hello' => 'world'],
            ],
            'baz' => 'another',
        ]);

        $assert->whereAll(dict[
            'foo.bar' => 'value',
            'foo.example' =>
                ArrayableStubObject::make(dict['hello' => 'world']),
            'baz' => ($value) ==> {
                return $value === 'another';
            },
        ]);
    }

    public function testAssertWhereAllFailsWhenAtLeastOnePropDoesNotMatchValue(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
            'baz' => 'example',
        ]);

        self::expectFailure(
            'Property [baz] was marked as invalid using a closure.',
            () ==> {

                $assert->whereAll(dict[
                    'foo' => 'bar',
                    'baz' => ($value) ==> {
                        return $value === 'foo';
                    },
                ]);
            },
        );
    }

    public function testAssertWhereTypeString(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
        ]);

        $assert->whereType('foo', 'string');
    }

    public function testAssertWhereTypeInteger(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 123,
        ]);

        $assert->whereType('foo', 'integer');
    }

    public function testAssertWhereTypeBoolean(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => true,
        ]);

        $assert->whereType('foo', 'boolean');
    }

    public function testAssertWhereTypeDouble(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 12.3,
        ]);

        $assert->whereType('foo', 'double');
    }

    public function testAssertWhereTypeArray(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => vec['bar', 'baz'],
            'bar' => dict['foo' => 'baz'],
        ]);

        $assert->whereType('foo', 'array');
        $assert->whereType('bar', 'array');
    }

    public function testAssertWhereTypeNull(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => null,
        ]);

        $assert->whereType('foo', 'null');
    }

    public function testAssertWhereAllType(): void {
        $assert = AssertableJson::fromArray(dict[
            'one' => 'foo',
            'two' => 123,
            'three' => true,
            'four' => 12.3,
            'five' => vec['foo', 'bar'],
            'six' => dict['foo' => 'bar'],
            'seven' => null,
        ]);

        $assert->whereAllType(dict[
            'one' => 'string',
            'two' => 'integer',
            'three' => 'boolean',
            'four' => 'double',
            'five' => 'array',
            'six' => 'array',
            'seven' => 'null',
        ]);
    }

    public function testAssertWhereTypeWhenWrongTypeIsGiven(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
        ]);

        self::expectFailure(
            'Property [foo] is not of expected type [integer].',
            () ==> {

                $assert->whereType('foo', 'integer');
            },
        );
    }

    public function testAssertWhereTypeWithUnionTypes(): void {
        $firstAssert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
        ]);

        $secondAssert = AssertableJson::fromArray(dict[
            'foo' => null,
        ]);

        $firstAssert->whereType('foo', vec['string', 'null']);
        $secondAssert->whereType('foo', vec['string', 'null']);
    }

    public function testAssertWhereTypeWhenWrongUnionTypeIsGiven(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 123,
        ]);

        self::expectFailure(
            'Property [foo] is not of expected type [string|null].',
            () ==> {

                $assert->whereType('foo', vec['string', 'null']);
            },
        );
    }

    public function testAssertWhereTypeWithPipeInUnionType(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
        ]);

        $assert->whereType('foo', 'string|null');
    }

    public function testAssertWhereTypeWithPipeInWrongUnionType(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => 'bar',
        ]);

        self::expectFailure(
            'Property [foo] is not of expected type [integer|null].',
            () ==> {

                $assert->whereType('foo', 'integer|null');
            },
        );
    }

    public function testAssertHasAll(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => dict[
                'bar' => 'value',
                'example' => dict['hello' => 'world'],
            ],
            'baz' => 'another',
        ]);

        $assert->hasAll(vec[
            'foo.bar',
            'foo.example',
            'baz',
        ]);
    }

    public function testAssertHasAllFailsWhenAtLeastOnePropMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => dict[
                'bar' => 'value',
                'example' => dict['hello' => 'world'],
            ],
            'baz' => 'another',
        ]);

        self::expectFailure(
            'Property [foo.baz] does not exist.',
            () ==> {

                $assert->hasAll(vec[
                    'foo.bar',
                    'foo.baz',
                    'baz',
                ]);
            },
        );
    }

    public function testAssertHasAllAcceptsMultipleArgumentsInsteadOfArray(
    ): void {
        $assert = AssertableJson::fromArray(dict[
            'foo' => dict[
                'bar' => 'value',
                'example' => dict['hello' => 'world'],
            ],
            'baz' => 'another',
        ]);

        $assert->hasAll('foo.bar', 'foo.example', 'baz');

        self::expectFailure(
            'Property [foo.baz] does not exist.',
            () ==> {

                $assert->hasAll('foo.bar', 'foo.baz', 'baz');
            },
        );
    }

    public function testAssertCountMultipleProps(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'key' => 'value',
                'prop' => 'example',
            ],
            'baz' => dict[
                'another' => 'value',
            ],
        ]);

        $assert->hasAll(dict[
            'bar' => 2,
            'baz' => 1,
        ]);
    }

    public function testAssertCountMultiplePropsFailsWhenPropMissing(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'key' => 'value',
                'prop' => 'example',
            ],
        ]);

        self::expectFailure(
            'Property [baz] does not exist.',
            () ==> {

                $assert->hasAll(dict[
                    'bar' => 2,
                    'baz' => 1,
                ]);
            },
        );
    }

    public function testTappable(): void {
        $assert = AssertableJson::fromArray(dict[
            'bar' => dict[
                'baz' => 'example',
                'prop' => 'value',
            ],
        ]);

        $called = new Ref(false);
        $assert->has('bar', (AssertableJson $assert) ==> {
            $assert->etc();
            $assert->tap((AssertableJson $_assert) ==> {
                $called->value = true;
            });
        });

        self::assertTrue(
            $called->value,
            'The scoped query was never actually called.',
        );
    }
}

<<__EntryPoint>>
async function laravel_testing_fluent_assert_test(): Awaitable<void> {
    await (new AssertTest())->run();
}
