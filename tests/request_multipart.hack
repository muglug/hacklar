namespace Hacklar\Test;

use namespace HH\Lib\C;
use type Illuminate\Http\{Request, Response, UploadedFile};
use type Illuminate\Session\{ArraySessionHandler, Store};
use type HackCompat\Validation\Rules;
use type Illuminate\Validation\Validator;

<<__EntryPoint>>
async function test_request_multipart(): Awaitable<void> {
    $request = Request::capture();
    $blank = $request->file('rows.blank') as nonnull;
    $kept = $request->file('rows.kept') as nonnull;
    $list = $request->file('list.0') as nonnull;
    invariant(
        $blank->getClientOriginalName() === 'blank.txt' &&
            $kept->getClientOriginalName() === 'kept.txt' &&
            $list->getClientOriginalName() === 'list.txt' &&
            $request->hasFile('rows') &&
            $request->hasFile('rows.blank') &&
            !$request->hasFile('rows.missing') &&
            $request->keys() === vec['rows', 'page', 'rows', 'list', 'avatar'],
        'Multipart fields keep their paths and identify uploaded files',
    );
    $inputs = $request->all();
    $rows = ($inputs['rows'] ?? null) as dict<_, _>;
    $file = ($rows['blank'] ?? null) as UploadedFile;
    $formRows = ($request->input('rows')) as dict<_, _>;
    invariant(
        \spl_object_hash($file) === \spl_object_hash($blank) &&
            ($rows['kept'] ?? null) === 'typed value' &&
            ($inputs['page'] ?? null) === '2' &&
            ($formRows['blank'] ?? null) === '  ',
        'Files fill blank input and preserve nonempty input and the raw form bag',
    );
    $files = $request->allFiles();
    $fileRows = ($files['rows'] ?? null) as dict<_, _>;
    $request->mergeIfMissing(dict['list.0' => 'do not replace the upload']);
    $selected = $request->all(vec['rows.kept', 'list.0', 'missing']);
    $selectedList = ($selected['list'] ?? null) as dict<_, _>;
    invariant(
        (
            ($fileRows['kept'] ?? null) as UploadedFile
        )->getClientOriginalName() ===
            'kept.txt' &&
            (
                ($selectedList[0] ?? null) as UploadedFile
            )->getClientOriginalName() ===
                'list.txt' &&
            !C\contains_key($request->array(), 'list') &&
            ($selected['rows'] ?? null) === dict['kept' => 'typed value'] &&
            C\contains_key($selected, 'missing') &&
            $selected['missing'] is null,
        'All files retains kept uploads and input selection preserves nested paths',
    );

    $picked = $request->only('list.0', 'rows.blank', 'page');
    $pickedList = ($picked['list'] ?? null) as dict<_, _>;
    $withoutBlank = $request->except('rows.blank');
    invariant(
        $request->exists('rows.blank', 'list.0', 'page') &&
            $request->hasAny(vec['missing', 'list.0']) &&
            $request->isNotFilled('list.0', 'rows.blank') &&
            $request->filled('rows.kept') &&
            $request->input('list.0', 'fallback') === 'fallback' &&
            (
                ($pickedList[0] ?? null) as UploadedFile
            )->getClientOriginalName() ===
                'list.txt' &&
            ($withoutBlank['rows'] ?? null) === dict['kept' => 'typed value'],
        'Combined selection sees uploaded files while keyed input and filled use form data',
    );
    $uploadSubset = dict[
        'list' => dict[0 => $list],
        'rows' => dict['blank' => $blank],
    ];
    invariant(
        $request->array() === $request->input() &&
            $request->collect()->all() === $request->array() &&
            $request->array('list.0') === dict[] &&
            $request->collect('rows.blank')->all() === dict[0 => '  '] &&
            $request->array(vec['list.0', 'rows.blank', 'absent']) ===
                $uploadSubset &&
            $request->collect(vec['list.0', 'rows.blank'])->all() ===
                $uploadSubset,
        'Selecting a list of keys can include uploads while direct projections use input',
    );
    $validator = new Validator(null, $request->all());
    $validator->field('list.0', vec[Validator::required()]);
    $validator->field('rows.kept', vec[Validator::required()]);
    $safe = $validator->safe();
    invariant(
        $safe->file('list.0') === $list &&
            $safe->file('rows.blank') is null &&
            $safe->file('rows.kept', $blank) === $blank,
        'Validated files retain the upload and use the fallback for non-files',
    );
    $avatar = $request->file('avatar') as nonnull;
    $fileRules =
        new Validator(null, dict['list' => $list, 'avatar' => $avatar]);
    $fileRules->setRules(dict[
        'list' => vec[
            Rules::file(),
            Rules::mimes('txt'),
            Rules::mimetypes('text/*'),
            Rules::extensions('TXT'),
            Rules::max(1),
        ],
        'avatar' => vec[
            Rules::image(),
            Rules::mimes('png'),
            Rules::dimensions('width=1', 'max_height=10', 'ratio=1/1'),
        ],
    ]);
    $rejected = new Validator(null, dict['list' => $list, 'avatar' => $avatar]);
    $rejected->setRules(dict[
        'list' => vec[Rules::image(true), Rules::mimes('jpg', 'pdf')],
        'avatar' => vec[
            Rules::dimensions('min_width=5'),
            Rules::mimetypes('application/pdf'),
            Rules::extensions('gif'),
        ],
    ]);
    $failed = $rejected->fails();
    $errors = $rejected->errors()->messages();
    invariant(
        $fileRules->passes() &&
            $failed &&
            $avatar->dimensions() === tuple(1, 1) &&
            $avatar->guessExtension() === 'png' &&
            $avatar->extension() === 'png' &&
            $list->getClientOriginalName() === 'list.txt' &&
            $list->getClientOriginalExtension() === 'txt' &&
            $list->getSize() === 7 &&
            $list->dimensions() is null &&
            C\count($errors['list'] ?? vec[]) === 2 &&
            C\count($errors['avatar'] ?? vec[]) === 3 &&
            C\contains(
                $errors['list'] ?? vec[],
                'The list field must be a file of type: jpg, pdf.',
            ),
        'File rules check uploads, MIME types, extensions and dimensions',
    );
    $store = new ArraySessionHandler();
    $session = await Store::open($store, 60, $request);
    $request->session = $session;
    $request->merge(dict['embedded' => vec[$list, 'retained']]);
    $request->flash();
    invariant(
        $request->old('page') === '2' &&
            $request->old('list.0', 'fallback') === 'fallback' &&
            $request->old('embedded') === dict[1 => 'retained'],
        'Flashing raw input includes query values and drops uploaded files',
    );
    $request->flashOnly(vec['rows.kept', 'rows.blank', 'list.0', 'embedded']);
    $saved = new Response(200, '');
    await $session->save($saved);
    $cookie = \HH\Lib\Str\split(
        \HH\Lib\Str\split($saved->headers['Set-Cookie'] ?? '', ';', 2)[0],
        '=',
        2,
    );
    $reloaded =
        new Request('GET', '/', '', dict[], dict[Store::COOKIE => $cookie[1]]);
    $reloaded->session = await Store::open($store, 60, $reloaded);
    invariant(
        $reloaded->old('rows.kept') === 'typed value' &&
            $reloaded->old('rows.blank') === '  ' &&
            $reloaded->old('list.0', 'fallback') === 'fallback' &&
            $reloaded->old('embedded') === dict[1 => 'retained'] &&
            $reloaded->old('page') is null,
        'Selected old input persists without uploading, renumbering, or retaining extra fields',
    );
    Response::json(dict['ok' => true])->send();
}
