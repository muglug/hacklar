namespace Hacklar\Test\Laravel\Http\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Http\Middleware\TrimStrings;
use type Illuminate\Http\{Request, Response};

final class TrimStringsTestNestedExcept extends TrimStrings {
    protected vec<string> $except = vec[
        'users.*.name',
        'orders.*.items.*.meta.title',
        'orders.*.items.*.meta.tags.*',
    ];
}

/**
 * Port of laravel/framework tests/Http/Middleware/TrimStringsTest.php.
 *
 * The invisible characters upstream writes literally are \u{...} escapes.
 * Each case merges the input into a new request and checks it in the $next
 * handler, which returns an empty response as handlers must; the anonymous
 * TrimStrings subclass is a named one. TrimStrings::except() is global,
 * so the test that sets it flushes the state afterwards.
 */
final class TrimStringsTest extends TestCase {
    private static async function assertTitle(
        string $title,
        string $expected,
    ): Awaitable<void> {
        $request = new Request('GET', '/');
        $request->merge(dict['title' => $title]);

        await (new TrimStrings())->handle($request, async $req ==> {
            self::assertSame($expected, $req->input('title'));
            return new Response('', 200);
        });
    }

    public async function test_no_zero_width_space_character_returns_the_same_string(
    ): Awaitable<void> {
        await self::assertTitle(
            "This title does not contain any zero-width space",
            'This title does not contain any zero-width space',
        );
    }

    public async function test_leading_zero_width_space_character_is_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "\u{200B}This title contains a zero-width space at the beginning",
            'This title contains a zero-width space at the beginning',
        );
    }

    public async function test_trailing_zero_width_space_character_is_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "This title contains a zero-width space at the end\u{200B}",
            'This title contains a zero-width space at the end',
        );
    }

    public async function test_leading_zero_width_non_breakable_space_character_is_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "\u{FEFF}This title contains a zero-width non-breakable space at the beginning",
            'This title contains a zero-width non-breakable space at the beginning',
        );
    }

    public async function test_leading_multiple_zero_width_non_breakable_space_characters_are_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "\u{FEFF}\u{FEFF}This title contains a zero-width non-breakable space at the beginning",
            'This title contains a zero-width non-breakable space at the beginning',
        );
    }

    public async function test_combination_of_leading_and_trailing_zero_width_non_breakable_space_and_zero_width_space_characters_are_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "\u{FEFF}\u{200B}\u{FEFF}This title contains a combination of zero-width non-breakable space and zero-width spaces characters at the beginning and the end\u{200B}",
            'This title contains a combination of zero-width non-breakable space and zero-width spaces characters at the beginning and the end',
        );
    }

    public async function test_leading_invisible_characters_are_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "\u{200E}This title contains a invisible character at the beginning",
            'This title contains a invisible character at the beginning',
        );
    }

    public async function test_trailing_invisible_characters_are_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "This title contains a invisible character at the end\u{200E}",
            'This title contains a invisible character at the end',
        );
    }

    public async function test_leading_multiple_invisible_characters_are_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "\u{200E}\u{200E}This title contains a invisible character at the beginning",
            'This title contains a invisible character at the beginning',
        );
    }

    public async function test_trailing_multiple_invisible_characters_are_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "This title contains a invisible character at the end\u{200E}\u{200E}",
            'This title contains a invisible character at the end',
        );
    }

    public async function test_combination_of_leading_and_trailing_multiple_invisible_characters_are_trimmed(
    ): Awaitable<void> {
        await self::assertTitle(
            "\u{200E}\u{200E}This title contains a combination of a invisible character at beginning and the end\u{200E}\u{200E}",
            'This title contains a combination of a invisible character at beginning and the end',
        );
    }

    public async function test_trim_strings_can_globally_ignore_certain_inputs(
    ): Awaitable<void> {
        $request = new Request('GET', '/');
        $request->merge(dict['globally_ignored_title' => ' test title ']);

        TrimStrings::except(vec['globally_ignored_title']);
        try {
            await (new TrimStrings())->handle($request, async $req ==> {
                self::assertSame(
                    ' test title ',
                    $req->input('globally_ignored_title'),
                );
                return new Response('', 200);
            });
        } finally {
            TrimStrings::flushState();
        }
    }

    public async function test_trim_strings_can_ignore_nested_attributes_using_wildcards(
    ): Awaitable<void> {
        $request = new Request('GET', '/');
        $request->merge(dict[
            'users' => vec[
                dict['name' => '  foo  ', 'role' => '  admin  '],
                dict['name' => '  bar  ', 'role' => '  editor  '],
            ],
            'teams' => vec[
                dict['name' => '  team  '],
            ],
            'orders' => vec[
                dict[
                    'items' => vec[
                        dict[
                            'meta' => dict[
                                'title' => '  foo  ',
                                'sku' => '  SKU-1  ',
                                'tags' => vec['  alpha  '],
                            ],
                        ],
                    ],
                ],
                dict[
                    'items' => vec[
                        dict[
                            'meta' => dict[
                                'title' => '  bar  ',
                                'sku' => '  SKU-2  ',
                                'tags' => vec['  beta  '],
                            ],
                        ],
                    ],
                ],
            ],
        ]);

        await (
            new TrimStringsTestNestedExcept()
        )->handle($request, async $req ==> {
            self::assertSame('  foo  ', $req->input('users.0.name'));
            self::assertSame('  bar  ', $req->input('users.1.name'));
            self::assertSame('admin', $req->input('users.0.role'));
            self::assertSame('editor', $req->input('users.1.role'));
            self::assertSame('team', $req->input('teams.0.name'));
            self::assertSame(
                '  foo  ',
                $req->input('orders.0.items.0.meta.title'),
            );
            self::assertSame('SKU-1', $req->input('orders.0.items.0.meta.sku'));
            self::assertSame(
                '  alpha  ',
                $req->input('orders.0.items.0.meta.tags.0'),
            );

            self::assertSame(
                '  bar  ',
                $req->input('orders.1.items.0.meta.title'),
            );
            self::assertSame('SKU-2', $req->input('orders.1.items.0.meta.sku'));
            self::assertSame(
                '  beta  ',
                $req->input('orders.1.items.0.meta.tags.0'),
            );
            return new Response('', 200);
        });
    }
}

<<__EntryPoint>>
async function laravel_http_middleware_trim_strings_test(): Awaitable<void> {
    await (new TrimStringsTest())->run();
}
