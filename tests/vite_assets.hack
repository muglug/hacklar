namespace Hacklar\Test;

use namespace HH\Lib\{C, File, OS, Str, Vec};
use namespace Hacklar;

<<__EntryPoint>>
async function vite_assets_tests(): Awaitable<void> {
    $root = OS\mkdtemp(\sys_get_temp_dir().'/larahack-vite.XXXXXX');
    using $outside = File\temporary_file('larahack-vite-outside-');
    $files = dict[
        'assets/Wallpaper café.svg' => '<svg></svg>',
        'assets/private.js' => 'do not serve',
        'assets/model.testformat' => 'test-packet',
    ];
    try {
        $vite = new \Illuminate\Foundation\Vite($root);
        try {
            $vite->render(vec['resources/js/app.tsx']);
            invariant_violation('Missing production manifest accepted');
        } catch (Hacklar\HttpError $error) {
            invariant($error->status === 503, 'Missing build returns 503');
        }
        \mkdir($root.'/.vite');
        \mkdir($root.'/assets');
        foreach ($files as $name => $content)
            \file_put_contents($root.'/'.$name, $content);
        \symlink($outside->getHandle()->getPath(), $root.'/assets/escape.svg');
        \symlink($root.'/.vite/manifest.json', $root.'/assets/build-info.json');

        $hash =
            'sha384-'.\base64_encode(\hash('sha384', 'app', true) as string);
        $manifest = \json_encode(dict[
            'resources/js/app.tsx' => dict[
                'file' => 'assets/app.js',
                'css' => vec['assets/app.css'],
                'imports' => vec['_shared.js'],
                'assets' => vec[
                    'assets/Wallpaper café.svg',
                    'assets/model.testformat',
                    'assets/escape.svg',
                    'assets/build-info.json',
                ],
                'integrity' => $hash,
            ],
            '_shared.js' => dict[
                'file' => 'assets/shared.js',
                'css' => vec['assets/shared.css'],
                'imports' => vec['_deep.js', 'resources/js/app.tsx'],
                'integrity' => $hash,
            ],
            '_deep.js' => dict[
                'file' => 'assets/deep.js',
                'css' => vec['assets/deep.css'],
            ],
            'resources/js/admin.tsx' => dict[
                'file' => 'assets/admin.js',
                'imports' => vec['_shared.js'],
            ],
            'resources/css/print.scss' => dict['file' => 'assets/print.css'],
            'resources/images/Wallpaper café.svg' => dict[
                'file' => 'assets/Wallpaper café.svg',
            ],
            'assets/app.css' =>
                dict['file' => 'assets/app.css', 'integrity' => $hash],
        ]) as string;
        \file_put_contents($root.'/.vite/manifest.json', $manifest);

        $configured = (new \Illuminate\Foundation\Vite($root))
            ->useBuildDirectory('/static/')
            ->useIntegrityKey(null)
            ->withEntryPoints(vec['resources/js/admin.tsx']);
        $nonce = $configured->useCspNonce('fixed-nonce');
        $generated = (new \Illuminate\Foundation\Vite($root))->useCspNonce();
        $html = $configured->toHtml();
        $preloads = $configured->preloadedAssets();
        $configured->flush();
        invariant(
            $nonce === 'fixed-nonce' &&
                $configured->cspNonce() === 'fixed-nonce' &&
                Str\length($generated) === 40 &&
                Str\contains($html, 'src="/static/assets/admin.js"') &&
                Str\contains($html, 'nonce="fixed-nonce"') &&
                !Str\contains($html, 'integrity=') &&
                ($preloads['/static/assets/shared.js'] ?? null) ===
                    dict[
                        'rel' => 'modulepreload',
                        'as' => 'script',
                        'nonce' => 'fixed-nonce',
                    ] &&
                ($preloads['/static/assets/deep.css'] ?? null) ===
                    dict[
                        'rel' => 'preload',
                        'as' => 'style',
                        'nonce' => 'fixed-nonce',
                    ] &&
                C\is_empty($configured->preloadedAssets()) &&
                $configured->asset('resources/images/Wallpaper café.svg') ===
                    '/static/assets/Wallpaper%20caf%C3%A9.svg' &&
                $configured->content('resources/images/Wallpaper café.svg') ===
                    '<svg></svg>' &&
                $configured->manifestHash() === \hash('sha256', $manifest),
            'Vite configuration shapes URLs, nonces, integrity and preloads',
        );
        \file_put_contents(
            $root.'/custom.json',
            '{"resources/js/app.tsx":{"file":"custom.js"}}',
        );
        $hot = $root.'/hot';
        $named = (new \Illuminate\Foundation\Vite($root))
            ->useManifestFilename('custom.json')
            ->useHotFile($hot);
        $beforeHot = $named->asset('resources/js/app.tsx');
        $wasHot = $named->isRunningHot();
        \file_put_contents($hot, 'http://localhost:5173');
        invariant(
            $beforeHot === '/build/custom.js' &&
                !$wasHot &&
                $named->hotFile() === $hot &&
                $named->isRunningHot() &&
                $named->manifestHash() is null &&
                (new \Illuminate\Foundation\Vite($root))->hotFile() is null,
            'A named manifest and a hot file are honoured',
        );
        \unlink($hot);
        \unlink($root.'/custom.json');

        $assets = $vite->render(
            vec[
                'resources/js/app.tsx',
                'resources/js/admin.tsx',
                'resources/css/print.scss',
                'resources/js/app.tsx',
            ],
            'test-nonce',
        );
        $html = await vite_markup($assets);
        $deepStyle = Str\search($html, '/build/assets/deep.css') as nonnull;
        $sharedStyle = Str\search($html, '/build/assets/shared.css') as nonnull;
        $appStyle = Str\search($html, '/build/assets/app.css') as nonnull;
        $count = (string $text, string $needle) ==>
            C\count(Str\split($text, $needle)) - 1;
        invariant(
            $assets['version'] === \hash('sha256', $manifest) &&
                $count($html, '/build/assets/app.js') === 1 &&
                $count($html, '/build/assets/shared.js') === 1 &&
                Str\contains(
                    $html,
                    'rel="modulepreload" href="/build/assets/deep.js"',
                ) &&
                Str\contains(
                    $html,
                    'rel="stylesheet" href="/build/assets/print.css"',
                ) &&
                $deepStyle < $sharedStyle &&
                $sharedStyle < $appStyle &&
                $count($html, 'nonce="test-nonce"') === 8 &&
                $count($html, 'integrity="'.$hash.'"') === 3 &&
                $count($html, 'crossorigin="anonymous"') === 3,
            'Manifest dependencies, deduplication, nonces and integrity',
        );
        invariant(
            $vite->asset('resources/images/Wallpaper café.svg') ===
                '/build/assets/Wallpaper%20caf%C3%A9.svg',
            'Static asset URLs encode individual path segments',
        );
        $image = $vite->serve('assets/Wallpaper café.svg');
        \ob_start();
        $image->send();
        $bytes = \ob_get_clean();
        invariant(
            $image->status === 200 &&
                ($image->headers['Content-Type'] ?? '') === 'image/svg+xml' &&
                ($image->headers['Cache-Control'] ?? '') ===
                    'public, max-age=31536000, immutable' &&
                ($image->headers['X-Content-Type-Options'] ?? '') ===
                    'nosniff' &&
                $bytes === '<svg></svg>',
            'Nested declared asset is streamed with its browser media type',
        );
        $packet = $vite->serve('assets/model.testformat');
        \ob_start();
        $packet->send();
        $packetBytes = \ob_get_clean();
        invariant(
            ($packet->headers['Content-Type'] ?? '') ===
                'application/octet-stream' &&
                $packetBytes === 'test-packet',
            'Manifest-declared assets with uncommon types get a download-safe media type',
        );
        foreach (
            vec[
                'assets/private.js',
                '../assets/private.js',
                'assets/../assets/private.js',
                'assets/%2e%2e/private.js',
                'assets/.hidden.js',
                '/assets/private.js',
                'manifest.json',
                '.vite/manifest.json',
                'assets/build-info.json',
                'assets/escape.svg',
            ] as $path
        ) {
            try {
                $vite->serve($path);
                invariant_violation('Nonpublic file was served');
            } catch (Hacklar\HttpError $error) {
                invariant($error->status === 404, 'Nonpublic file returns 404');
            }
        }

        $flatManifest = '{"resources/js/app.tsx":{"file":"app-updated.js"}}';
        \file_put_contents($root.'/manifest.json', $flatManifest);
        $updated = $vite->render(vec['resources/js/app.tsx']);
        $flat = await vite_markup($updated);
        invariant(
            $updated['version'] === \hash('sha256', $flatManifest) &&
                $vite->asset('resources/js/app.tsx') ===
                    '/build/app-updated.js' &&
                Str\contains($flat, '/build/app-updated.js'),
            'Flat manifest takes precedence and an existing instance sees a new build',
        );

        $development =
            new \Illuminate\Foundation\Vite($root, true, 'https://[::1]:5173/');
        $dev = $development->render(
            vec[
                'resources/js/app.tsx',
                'resources/css/print screen.scss',
                'resources/js/app.tsx',
            ],
            'dev-nonce',
        );
        $devHtml = await vite_markup($dev);
        invariant(
            $dev['version'] === 'development' &&
                $count($devHtml, '/@vite/client') === 1 &&
                $count($devHtml, '/resources/js/app.tsx') === 1 &&
                Str\contains(
                    $devHtml,
                    'src="https://[::1]:5173/@vite/client"',
                ) &&
                Str\contains(
                    $devHtml,
                    'href="https://[::1]:5173/resources/css/print%20screen.scss"',
                ) &&
                $count($devHtml, 'nonce="dev-nonce"') === 3 &&
                !Str\contains($devHtml, 'integrity='),
            'Explicit development origin emits HMR and deduplicated source tags',
        );
        $relative = await vite_markup(
            (new \Illuminate\Foundation\Vite($root, true))->render(
                vec['resources/js/app.tsx'],
            ),
        );
        invariant(
            Str\contains($relative, 'src="/@vite/client"') &&
                Str\contains($relative, 'src="/resources/js/app.tsx"'),
            'Same-origin development works through the Vite proxy',
        );
        foreach (
            vec[
                '//vite.example.test',
                'https://vite.example.test/app',
                'https://user@vite.example.test',
            ] as $origin
        ) {
            try {
                new \Illuminate\Foundation\Vite($root, true, $origin);
                invariant_violation('Unexpected development origin');
            } catch (\HH\InvariantException $error) {
                invariant(
                    Str\contains(
                        $error->getMessage(),
                        'HTTP(S) Vite development origin',
                    ),
                    'Reject invalid Vite origin',
                );
            }
        }
    } finally {
        foreach (
            vec[
                'assets/escape.svg',
                'assets/build-info.json',
                '.vite/manifest.json',
                'manifest.json',
            ] as $name
        ) {
            if (\is_file($root.'/'.$name) || \is_link($root.'/'.$name))
                \unlink($root.'/'.$name);
        }
        foreach ($files as $name => $_)
            if (\is_file($root.'/'.$name)) \unlink($root.'/'.$name);
        foreach (vec['/.vite', '/assets', ''] as $name)
            if (\is_dir($root.$name)) \rmdir($root.$name);
    }
    echo "Vite assets passed\n";
}

async function vite_markup(Hacklar\VitePageAssets $assets): Awaitable<string> {
    $tags =
        await Vec\map_async($assets['tags'], $tag ==> $tag->toStringAsync());
    return Str\join($tags, "\n");
}
