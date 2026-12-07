namespace Laravel\Search;

use namespace HH\Lib\{C, Regex, Str, Vec};
enum SearchRanking: string as string {
    TEXT = 'text';
    SEMANTIC = 'semantic';
    HYBRID = 'hybrid';
}

type ApplicationEmbedding = shape(
    'dimensions' => int,
    'embed' => \Laravel\Search\EmbedText,
    ?'document' => (function(dict<string, string>): string),
);

type EngineEmbedding = shape(
    ?'model' => string,
    ?'source' => string,
    ?'api_key' => string,
    ?'name' => string,
    ?'url' => string,
);

final class RemoteSearchVectors {
    const string FIELD = 'embedding';
    const string MANAGED = 'larahack';
    const string INPUT = 'embedding_input';

    private function __construct(
        private ?\Laravel\Search\ApplicationEmbedding $application,
        private ?\Laravel\Search\EngineEmbedding $engine,
    ) {}

    public static function application(
        \Laravel\Search\ApplicationEmbedding $options,
    ): \Laravel\Search\RemoteSearchVectors {
        invariant(
            $options['dimensions'] > 0,
            'Expected positive embedding dimensions',
        );
        return new \Laravel\Search\RemoteSearchVectors($options, null);
    }

    public static function engine(
        \Laravel\Search\EngineEmbedding $options,
    ): \Laravel\Search\RemoteSearchVectors {
        return new \Laravel\Search\RemoteSearchVectors(null, $options);
    }

    public function validate(\Laravel\Search\SearchDriver $driver): void {
        $engine = $this->engine;
        if ($engine is null) return;
        $name = $engine['name'] ?? null;
        if ($name is nonnull) {
            invariant(
                $driver === \Laravel\Search\SearchDriver::MEILI &&
                    Regex\matches($name, re'/^[A-Za-z0-9_-]+$/D'),
                'A named existing embedder is available in Meilisearch',
            );
            return;
        }
        invariant(
            ($engine['model'] ?? '') !== '',
            'Configure an engine embedding model',
        );
        if ($driver === \Laravel\Search\SearchDriver::MEILI) {
            $source = $engine['source'] ?? '';
            invariant(
                $source === 'huggingFace' ||
                    ($source === 'openAi' && ($engine['api_key'] ?? '') !== ''),
                'Configure a Hugging Face or OpenAI embedder for Meilisearch',
            );
        }
    }

    public function meiliName(): string {
        if ($this->application is nonnull) return self::FIELD;
        return $this->engine['name'] ?? self::MANAGED;
    }

    public function meiliSettings(vec<string> $fields): dict<string, mixed> {
        $manual = $this->application;
        if ($manual is nonnull)
            return dict[
                self::FIELD => dict[
                    'source' => 'userProvided',
                    'dimensions' => $manual['dimensions'],
                ],
            ];
        $engine = $this->engine as nonnull;
        if (($engine['name'] ?? null) is nonnull) return dict[];
        $settings = dict[
            'source' => $engine['source'] ?? '',
            'model' => $engine['model'] ?? '',
            'documentTemplate' =>
                Str\join(Vec\map($fields, $f ==> '{{doc.'.$f.'}}'), "\n\n"),
        ];
        $key = $engine['api_key'] ?? '';
        if ($key !== '') $settings['apiKey'] = $key;
        $url = $engine['url'] ?? '';
        if ($url !== '') $settings['url'] = $url;
        return dict[self::MANAGED => $settings];
    }

    public function typesenseField(vec<string> $fields): dict<string, mixed> {
        $definition = dict[
            'name' => self::FIELD,
            'type' => 'float[]',
            'optional' => true,
        ];
        $manual = $this->application;
        if ($manual is nonnull) {
            $definition['num_dim'] = $manual['dimensions'];
            return $definition;
        }
        $model = dict['model_name' => $this->engine['model'] ?? ''];
        $key = $this->engine['api_key'] ?? '';
        if ($key !== '') $model['api_key'] = $key;
        $url = $this->engine['url'] ?? '';
        if ($url !== '') $model['url'] = $url;
        $definition['embed'] =
            dict['from' => $fields, 'model_config' => $model];
        return $definition;
    }

    public function pufferSchema(): dict<string, dict<string, mixed>> {
        $manual = $this->application;
        if ($manual is nonnull)
            return dict[
                self::FIELD => dict[
                    'type' => '['.(string)$manual['dimensions'].']f32',
                    'ann' => true,
                ],
            ];
        return dict[
            self::INPUT => dict[
                'type' => 'string',
                'embed' => $this->engine['model'] ?? '',
                'filterable' => false,
            ],
        ];
    }

    public async function record(
        \Laravel\Search\SearchDriver $driver,
        dict<string, string> $fields,
    ): Awaitable<dict<string, mixed>> {
        $manual = $this->application;
        if ($manual is null) {
            if ($driver !== \Laravel\Search\SearchDriver::TURBOPUFFER)
                return dict[];
            $text = self::documentText($fields);
            return dict[self::INPUT => $text === '' ? ' ' : $text];
        }
        $document = $manual['document'] ?? self::documentText<>;
        $text = Str\trim($document($fields));
        $vector = null;
        if ($text !== '') $vector = await $this->query($text);
        if ($driver === \Laravel\Search\SearchDriver::MEILI)
            return dict[
                '_vectors' => dict[
                    self::FIELD => $vector ??
                        dict['regenerate' => false, 'embeddings' => vec[]],
                ],
            ];
        if (
            $driver === \Laravel\Search\SearchDriver::TURBOPUFFER &&
            $vector is null
        )
            $vector = Vec\fill($manual['dimensions'], 0.0);
        return dict[self::FIELD => $vector];
    }

    public async function query(string $text): Awaitable<?vec<float>> {
        $manual = $this->application;
        if ($manual is null) return null;
        $vector = await ($manual['embed'])($text);
        invariant(
            C\count($vector) === $manual['dimensions'],
            'Search embedder returned unexpected dimensions',
        );
        $hasSignal = false;
        foreach ($vector as $component) {
            invariant(
                \is_finite($component),
                'Search embedding must have finite components',
            );
            $hasSignal = $hasSignal || $component !== 0.0;
        }
        invariant($hasSignal, 'Search embedding must have a nonzero component');
        return $vector;
    }

    private static function documentText(dict<string, string> $fields): string {
        return Str\join(
            Vec\filter(Vec\map($fields, Str\trim<>), $text ==> $text !== ''),
            "\n\n",
        );
    }
}
