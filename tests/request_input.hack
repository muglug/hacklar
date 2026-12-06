namespace Lara\Test;

use namespace HH\Lib\C;
use type Illuminate\Http\{Request, UploadedFile};

function request_form_mutation(): void {
    $request = new Request(
        'POST',
        '/',
        'raw form body',
        dict[],
        dict[],
        dict[
            'page' => '2',
            'query' => dict['sort' => null],
            'profile' => dict['queryOnly' => true],
        ],
    );
    $request->form = dict[
        'profile' => dict['name' => 'Ada', 'nickname' => null],
        'optional' => null,
        'literal.dot' => null,
        'enabled' => false,
        'users' => vec[dict['id' => 1, 'name' => 'Original']],
        'count' => 0,
        'scalar' => 'previous',
    ];
    $merged = $request
        ->merge(dict[
            'profile.name' => 'Grace',
            'users.0.name' => 'Existing',
            'users.1.name' => 'Appended',
            'scalar.nested' => true,
            3 => 'numeric top-level',
        ])
        ->mergeIfMissing(dict[
            'profile.name' => 'do not replace',
            'profile.nickname' => 'do not replace null',
            'optional' => 'do not replace null',
            'literal.dot' => 'do not replace literal key',
            'enabled' => 'do not replace false',
            'count' => 'do not replace zero',
            'page' => 'do not write the query fallback',
            'query.sort' => 'do not replace null query fallback',
            'profile.queryOnly' =>
                'add because the form shadows the query profile',
            'status' => 'new',
        ]);
    invariant(
        $merged->form ===
            dict[
                'profile' => dict[
                    'name' => 'Grace',
                    'nickname' => null,
                    'queryOnly' =>
                        'add because the form shadows the query profile',
                ],
                'optional' => null,
                'literal.dot' => null,
                'enabled' => false,
                'users' => vec[
                    dict['id' => 1, 'name' => 'Existing'],
                    dict['name' => 'Appended'],
                ],
                'count' => 0,
                'scalar' => dict['nested' => true],
                3 => 'numeric top-level',
                'status' => 'new',
            ] &&
            /* HAKANA_IGNORE[StrictObjectEquality] Verify the fluent methods return the mutated request. */
            $request === $merged &&
            ($request->input()['page'] ?? null) === '2' &&
            $request->body === 'raw form body',
        'Form merging uses nested input paths and preserves existing values and query fallback',
    );
    $replaced = $request->replace(dict['only.literal' => 'remain literal']);
    invariant(
        $replaced->form === dict['only.literal' => 'remain literal'] &&
            $request->input() ===
                dict[
                    'only.literal' => 'remain literal',
                    'page' => '2',
                    'query' => dict['sort' => null],
                    'profile' => dict['queryOnly' => true],
                ],
        'Replacing form input preserves literal keys and leaves query fallback available',
    );
}

function request_query_mutation(): void {
    foreach (vec['GET', 'HEAD'] as $method) {
        $request = new Request(
            $method,
            '/',
            '',
            dict[],
            dict[],
            dict['filters' => dict['old' => true]],
        );
        $request->form = dict['untouched' => true];
        $before = $request
            ->merge(dict['filters.new' => true])
            ->mergeIfMissing(dict['filters.old' => false, 'page' => 3]);
        invariant(
            $before->query ===
                dict[
                    'filters' => dict['old' => true, 'new' => true],
                    'page' => 3,
                ] &&
                $request->input() === $before->query &&
                $request->form === dict['untouched' => true],
            'GET and HEAD mutate the query bag',
        );
        invariant(
            $request->replace(dict['q' => 'query term'])->query('q') ===
                'query term' &&
                $request->input() === dict['q' => 'query term'],
            'Replacing the query bag removes its old values',
        );
    }
}

function request_json_mutation(): void {
    $body = '{"items":[{"priority":null}],"first":true}';
    $request = new Request(
        'GET',
        '/',
        $body,
        dict['content-type' => 'application/vnd.example+json; charset=utf-8'],
        dict[],
        dict['first' => false, 'page' => null],
    );
    $request
        ->mergeIfMissing(dict['page' => 1, 'items.0.priority' => 'skip'])
        ->merge(
            dict['items.0.note' => 'normalized', 'items.3.note' => 'sparse'],
        );
    $input = $request->input();
    invariant(
        $request->json() ===
            dict[
                'items' => dict[
                    0 => dict['priority' => null, 'note' => 'normalized'],
                    3 => dict['note' => 'sparse'],
                ],
                'first' => true,
            ] &&
            C\contains_key($input, 'page') &&
            $input['page'] is null &&
            $request->query === dict['first' => false, 'page' => null],
        'JSON input takes precedence over GET query input and sparse paths preserve numeric keys',
    );
    invariant(
        $request->replace(dict[])->json() === dict[] &&
            $request->body === $body &&
            $request->input() === dict['first' => false, 'page' => null],
        'JSON replacement may be empty and keeps the public body and query intact',
    );
    $request->body = '{"changed":"outside normalization"}';
    invariant(
        $request->json() === dict['changed' => 'outside normalization'],
        'An explicit change to the raw body provides fresh JSON input',
    );
}

function request_input_collection(): void {
    $noFile = dict['empty' => dict['error' => \UPLOAD_ERR_NO_FILE]];
    $request = new Request(
        'POST',
        '/',
        '',
        dict[],
        dict[],
        dict['count' => 4, 'page' => 2],
        '',
        dict[
            'count' => 0,
            'rows' => vec[dict['name' => null]],
            'a.b' => 'literal',
        ],
        '',
        'http',
        $noFile,
    );
    invariant(
        $request->all() === $request->input() &&
            $request->all(vec[]) === $request->input() &&
            $request->keys() === vec['count', 'rows', 'a.b', 'page', 'empty'] &&
            !$request->hasFile('empty') &&
            $request->allFiles() === dict[] &&
            UploadedFile::collect($noFile, 'empty') === dict[],
        'Input collection retains values and skips an unselected file',
    );
    invariant(
        $request->all('rows.0.name', 'a.b', 'count', 'missing') ===
            dict[
                'rows' => dict[0 => dict['name' => null]],
                'a' => dict['b' => 'literal'],
                'count' => 0,
                'missing' => null,
            ] &&
            $request->all(vec['page']) === dict['page' => 2],
        'All selects exact or dotted paths and includes absent keys as null',
    );
}

<<__EntryPoint>>
function test_request_input(): void {
    request_form_mutation();
    request_query_mutation();
    request_json_mutation();
    request_input_collection();
    echo "Request input mutation passed\n";
}
