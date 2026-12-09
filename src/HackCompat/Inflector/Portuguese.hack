namespace HackCompat\Inflector;

use namespace HH\Lib\Dict;

/**
 * The Portuguese rules of Doctrine Inflector 2.x
 * (Doctrine\Inflector\Rules\Portuguese\Inflectible and Uninflected), in
 * the order Doctrine applies them. Doctrine's Portuguese patterns carry
 * their own delimiters and modifiers, so Ruleset uses them as written.
 * IRREGULAR maps singular to plural; singularizing uses it flipped.
 *
 * The rule data is from Doctrine Inflector, Copyright (c) 2006-2015
 * Doctrine Project, under the MIT license.
 */
final class Portuguese {
    const vec<(string, string)> SINGULAR = vec[
        tuple('/^(g|)ases$/i', '\\1ás'),
        tuple('/(japon|escoc|ingl|dinamarqu|fregu|portugu)eses$/i', '\\1ês'),
        tuple('/(ae|ao|oe)s$/', 'ao'),
        tuple('/(ãe|ão|õe)s$/', 'ão'),
        tuple('/^(.*[^s]s)es$/i', '\\1'),
        tuple('/sses$/i', 'sse'),
        tuple('/ns$/i', 'm'),
        tuple('/(r|t|f|v)is$/i', '\\1il'),
        tuple('/uis$/i', 'ul'),
        tuple('/ois$/i', 'ol'),
        tuple('/eis$/i', 'ei'),
        tuple('/éis$/i', 'el'),
        tuple('/([^p])ais$/i', '\\1al'),
        tuple('/(r|z)es$/i', '\\1'),
        tuple('/^(á|gá)s$/i', '\\1s'),
        tuple('/([^ê])s$/i', '\\1'),
    ];

    const vec<(string, string)> PLURAL = vec[
        tuple('/^(alem|c|p)ao$/i', '\\1aes'),
        tuple('/^(irm|m)ao$/i', '\\1aos'),
        tuple('/ao$/i', 'oes'),
        tuple('/^(alem|c|p)ão$/i', '\\1ães'),
        tuple('/^(irm|m)ão$/i', '\\1ãos'),
        tuple('/ão$/i', 'ões'),
        tuple('/^(|g)ás$/i', '\\1ases'),
        tuple('/^(japon|escoc|ingl|dinamarqu|fregu|portugu)ês$/i', '\\1eses'),
        tuple('/m$/i', 'ns'),
        tuple('/([^aeou])il$/i', '\\1is'),
        tuple('/ul$/i', 'uis'),
        tuple('/ol$/i', 'ois'),
        tuple('/el$/i', 'eis'),
        tuple('/al$/i', 'ais'),
        tuple('/(z|r)$/i', '\\1es'),
        tuple('/(s)$/i', '\\1'),
        tuple('/$/', 's'),
    ];

    const dict<string, string> IRREGULAR = dict[
        'abdomen' => 'abdomens',
        'alemão' => 'alemães',
        'artesã' => 'artesãos',
        'álcool' => 'álcoois',
        'árvore' => 'árvores',
        'bencão' => 'bencãos',
        'cão' => 'cães',
        'campus' => 'campi',
        'cadáver' => 'cadáveres',
        'capelão' => 'capelães',
        'capitão' => 'capitães',
        'chão' => 'chãos',
        'charlatão' => 'charlatães',
        'cidadão' => 'cidadãos',
        'consul' => 'consules',
        'cristão' => 'cristãos',
        'difícil' => 'difíceis',
        'email' => 'emails',
        'escrivão' => 'escrivães',
        'fóssil' => 'fósseis',
        'gás' => 'gases',
        'germens' => 'germen',
        'grão' => 'grãos',
        'hífen' => 'hífens',
        'irmão' => 'irmãos',
        'liquens' => 'liquen',
        'mal' => 'males',
        'mão' => 'mãos',
        'orfão' => 'orfãos',
        'país' => 'países',
        'pai' => 'pais',
        'pão' => 'pães',
        'projétil' => 'projéteis',
        'réptil' => 'répteis',
        'sacristão' => 'sacristães',
        'sotão' => 'sotãos',
        'tabelião' => 'tabeliães',
    ];

    const vec<string> UNINFLECTED = vec[
        'tórax',
        'tênis',
        'ônibus',
        'lápis',
        'fênix',
    ];

    public static function singularRuleset(): Ruleset {
        return new Ruleset(
            self::SINGULAR,
            self::UNINFLECTED,
            Dict\flip(self::IRREGULAR),
        );
    }

    public static function pluralRuleset(): Ruleset {
        return new Ruleset(self::PLURAL, self::UNINFLECTED, self::IRREGULAR);
    }
}
