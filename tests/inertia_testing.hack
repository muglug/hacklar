namespace Hacklar\Test;

use namespace HH\Lib\C;
use namespace Hacklar;
use type HH\Lib\Ref;

<<__EntryPoint>>
async function verify_inertia_testing(): Awaitable<void> {
    $visits = new Ref<vec<dict<string, string>>>(vec[]);
    $client = await Hacklar\Testing\Client::create(
        \App\migrations(),
        $db ==> inertia_testing_application($db, $visits),
    );
    try {
        await $client->actingAs(
            new Hacklar\BrowserAuth($client->db),
            'report reader',
        );
        $path = '/report?q=top%20posts&tag%5B%5D=one&tag%5B%5D=two';
        $page = await $client->inertia($path, dict['X-Team' => 'reports']);
        $page->assertStatus(200)
            ->assertComponent('Reports/Index')
            ->assertUrl($path)
            ->assertProp(
                'posts.0',
                dict['title' => '</script> & "', 'id' => 42],
            )
            ->assertProp('filters.date', null)
            ->assertPropMissing('filters.user_id')
            ->assertPropMissing('totals')
            ->assertFlash('notice.text', 'Report saved')
            ->assertDeferred('default', vec['totals'])
            ->assertDeferred('sidebar', vec['teams']);
        invariant(
            $page->prop<int>('posts.0.id') === 42,
            'Typed props support array offsets',
        );
        invariant(
            $page->prop<?string>('filters.date') is null,
            'Null props remain present',
        );

        $filtered = await $page->reloadOnly('filters.query');
        $filtered->assertComponent('Reports/Index')
            ->assertUrl($path)
            ->assertProp('filters', dict['query' => 'top posts'])
            ->assertProp('viewer', 'report reader')
            ->assertPropMissing('posts');
        $last = C\lastx($visits->value);
        invariant(
            ($last['x-inertia'] ?? null) === 'true' &&
                ($last['x-inertia-version'] ?? null) === 'report-v1' &&
                ($last['x-inertia-partial-component'] ?? null) ===
                    'Reports/Index' &&
                ($last['accept'] ?? null) === 'text/html' &&
                ($last['x-team'] ?? null) === 'reports',
            'Partial visits send the page version and reuse the original client headers',
        );
        $except = await $filtered->reloadExcept('filters.date', 'totals');
        $except->assertProp('filters.team', 'reports')
            ->assertPropMissing('filters.date')
            ->assertPropMissing('totals')
            ->assertProp('posts.0.id', 42);

        $sidebar = await $page->loadDeferred('sidebar');
        $sidebar->assertProp('teams.0.name', 'Editorial')
            ->assertPropMissing('totals');
        $allDeferred = await $page->loadDeferred();
        $allDeferred->assertProp('teams.0.name', 'Editorial')
            ->assertProp('totals.visits', 120)
            ->assertPropMissing('posts');
        $again = await $sidebar->reload();
        $again->assertProp('posts.0.id', 42)
            ->assertPropMissing('totals')
            ->assertDeferred('sidebar', vec['teams']);

        $json = await $client->inertia($path, dict['X-Inertia' => 'true']);
        $json->assertComponent('Reports/Index')
            ->assertProp('viewer', 'report reader');

        try {
            $page->assertPropMissing('filters.date');
            invariant_violation(
                'Expected a present null prop to fail the missing assertion',
            );
        } catch (\HH\InvariantException $error) {
            invariant(
                $error->getMessage() === 'Unexpected Inertia prop filters.date',
                'Missing assertions distinguish a null value',
            );
        }
        try {
            await $client->inertia('/plain-json');
            invariant_violation(
                'Expected a non-Inertia response to fail parsing',
            );
        } catch (\HH\InvariantException $error) {
            invariant(
                $error->getMessage() ===
                    'Expected an Inertia page, got HTTP 200',
                'Ordinary JSON is not treated as a page',
            );
        }
        echo "Inertia page assertions and reload tests passed\n";
    } finally {
        await $client->db->close();
    }
}

function inertia_testing_application(
    \Illuminate\Database\Connection $db,
    Ref<vec<dict<string, string>>> $visits,
): \Illuminate\Foundation\Application {
    $auth = new Hacklar\BrowserAuth($db);
    $sessions = new \Illuminate\Session\Middleware\StartSession(
        new \Illuminate\Session\DatabaseSessionHandler($db),
        60,
    );
    $inertia = new \Laravel\Inertia\Inertia(
        __DIR__,
        true,
        null,
        '',
        dict[],
        shape('version' => $_ ==> 'report-v1'),
    );
    return \Illuminate\Foundation\Application::configure()->withRouting((
        $router,
        $_,
    ) ==> {
        $router->get(
            '/report',
            $request ==> $sessions->handle($request, async $r ==> {
                $visits->value[] = $r->headers;
                $viewer = await $auth->user($r);
                if (($r->headers['x-inertia'] ?? '') !== 'true') {
                    \Laravel\Inertia\Inertia::flash(
                        $r,
                        'notice',
                        dict['text' => 'Report saved'],
                    );
                }
                return await $inertia->page($r, 'Reports/Index', dict[
                    'viewer' => new \Laravel\Inertia\InertiaProp(
                        async () ==> $viewer,
                        shape('load' => \Laravel\Inertia\PropLoad::ALWAYS),
                    ),
                    'posts' =>
                        vec[dict['id' => 42, 'title' => '</script> & "']],
                    'filters' => dict[
                        'query' => $r->query['q'] ?? '',
                        'team' => $r->headers['x-team'] ?? '',
                        'date' => null,
                    ],
                    'totals' => new \Laravel\Inertia\InertiaProp(
                        async () ==> dict['visits' => 120],
                        shape('load' => \Laravel\Inertia\PropLoad::DEFERRED),
                    ),
                    'teams' => new \Laravel\Inertia\InertiaProp(
                        async () ==> vec[dict['name' => 'Editorial']],
                        shape(
                            'load' => \Laravel\Inertia\PropLoad::DEFERRED,
                            'group' => 'sidebar',
                        ),
                    ),
                ]);
            }),
        );
        $router->get(
            '/plain-json',
            async $_ ==> \Illuminate\Http\Response::json(
                dict['component' => 'Reports/Index'],
            ),
        );
    })
        ->create();
}
