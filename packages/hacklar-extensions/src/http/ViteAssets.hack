namespace Hacklar;

use namespace Facebook\XHP\Core;
use type Facebook\XHP\HTML\{link, script};
use namespace HH\Lib\{C, Regex, Str, Vec};
type VitePageAssets = shape('tags' => vec<Core\node>, 'version' => string);

type ViteChunk = shape(
    'file' => string,
    'css' => vec<string>,
    'imports' => vec<string>,
    ?'dynamicImports' => vec<string>,
);

type ViteBuild = shape(
    'entries' => dict<string, \Hacklar\ViteChunk>,
    'files' => keyset<string>,
    'integrity' => dict<string, string>,
    'version' => string,
);
