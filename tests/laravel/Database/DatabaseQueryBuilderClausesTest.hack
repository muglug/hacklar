namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\{Comparison, Dialect, Direction, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Query\Grammars\{
    MariaDbGrammar,
    MySqlGrammar,
    SQLiteGrammar,
};

/**
 * Port of the where, having, order, join-clause, update, delete and upsert
 * cases of laravel/framework tests/Database/DatabaseQueryBuilderTest.php,
 * which compile through the grammar's where<Type>(), compileHaving*(),
 * compileUpdate*(), compileDelete*() and compileUpsert() compilers.
 * DatabaseQueryBuilderTest.hack ports the select, join, union, insert and
 * aggregate cases and defines the RecordingExecutor these use.
 *
 * Hack-forced differences:
 * - The typed builder takes the users and posts models' column labels
 *   instead of string columns, writes keywords in upper case and starts
 *   from every column of the table rather than "*".
 * - JoinClause extends Builder<TJoined>, so a join's where clauses take
 *   the joined table's labels and compile qualified; Laravel's closure
 *   form of on() is whereNested().
 * - Updates, deletes and upserts are checked through the grammar's
 *   compileUpdate(), compileDelete() and compileUpsert(), which take the
 *   statement's typed parts, rather than through connection mocks.
 * - SQLite compares date parts with the bound text directly, without
 *   Laravel's "cast(? as text)".
 * - whereFullText() qualifies its columns with the table.
 *
 * Left out:
 * - PostgreSQL and SQL Server cases.
 * - OR chains on the main builder, which group each alternative in
 *   parentheses, and whereNot(), which compiles as NOT COALESCE(...).
 * - Cases that pass arrays, closures or operators as strings (dynamic
 *   wheres, array conditions, "sounds like"), which the typed API cannot
 *   express.
 */
final class DatabaseQueryBuilderClausesTest extends TestCase {
    const string USERS =
        'SELECT `id`, `name`, `email`, `bio`, `score` FROM `users`';

    public function testBasicWheres(): void {
        $builder = self::users()->where(#id, 1);
        self::assertSame(self::USERS.' WHERE `id` = ?', self::sql($builder));
        self::assertSame(vec[1], $builder->getBindings());
    }

    public function testWhereBetweens(): void {
        $builder = self::users()->whereBetween(#id, tuple(1, 2));
        self::assertSame(
            self::USERS.' WHERE `id` BETWEEN ? AND ?',
            self::sql($builder),
        );
        self::assertSame(vec[1, 2], $builder->getBindings());

        $builder = self::users()->whereNotBetween(#id, tuple(1, 2));
        self::assertSame(
            self::USERS.' WHERE `id` NOT BETWEEN ? AND ?',
            self::sql($builder),
        );
    }

    public function testWhereBetweenColumns(): void {
        $builder =
            self::users()->whereBetweenColumns(#id, tuple(#score, #score));
        self::assertSame(
            self::USERS.' WHERE `id` BETWEEN `score` AND `score`',
            self::sql($builder),
        );

        $builder =
            self::users()->whereNotBetweenColumns(#id, tuple(#score, #score));
        self::assertSame(
            self::USERS.' WHERE `id` NOT BETWEEN `score` AND `score`',
            self::sql($builder),
        );
    }

    public function testWhereValueBetween(): void {
        $builder = self::users()->whereValueBetween(5, tuple(#id, #score));
        self::assertSame(
            self::USERS.' WHERE ? BETWEEN `id` AND `score`',
            self::sql($builder),
        );
        self::assertSame(vec[5], $builder->getBindings());

        $builder = self::users()->whereValueNotBetween(5, tuple(#id, #score));
        self::assertSame(
            self::USERS.' WHERE ? NOT BETWEEN `id` AND `score`',
            self::sql($builder),
        );
    }

    public function testBasicWhereIns(): void {
        $builder = self::users()->whereIn(#id, vec[1, 2, 3]);
        self::assertSame(
            self::USERS.' WHERE `id` IN (?, ?, ?)',
            self::sql($builder),
        );
        self::assertSame(vec[1, 2, 3], $builder->getBindings());
    }

    public function testBasicWhereNotIns(): void {
        $builder = self::users()->whereNotIn(#id, vec[1, 2, 3]);
        self::assertSame(
            self::USERS.' WHERE `id` NOT IN (?, ?, ?)',
            self::sql($builder),
        );
        self::assertSame(vec[1, 2, 3], $builder->getBindings());
    }

    public function testEmptyWhereIns(): void {
        $builder = self::users()->whereIn(#id, vec[]);
        self::assertSame(self::USERS.' WHERE 0 = 1', self::sql($builder));
        self::assertSame(vec[], $builder->getBindings());
    }

    public function testEmptyWhereNotIns(): void {
        $builder = self::users()->whereNotIn(#id, vec[]);
        self::assertSame(self::USERS.' WHERE 1 = 1', self::sql($builder));
        self::assertSame(vec[], $builder->getBindings());
    }

    public function testWhereIntegerInRaw(): void {
        $builder = self::users()->whereIntegerInRaw(#id, vec[1, 2]);
        self::assertSame(
            self::USERS.' WHERE `id` IN (1, 2)',
            self::sql($builder),
        );
        self::assertSame(vec[], $builder->getBindings());
    }

    public function testWhereIntegerNotInRaw(): void {
        $builder = self::users()->whereIntegerNotInRaw(#id, vec[1, 2]);
        self::assertSame(
            self::USERS.' WHERE `id` NOT IN (1, 2)',
            self::sql($builder),
        );
    }

    public function testEmptyWhereIntegerInRaw(): void {
        self::assertSame(
            self::USERS.' WHERE 0 = 1',
            self::sql(self::users()->whereIntegerInRaw(#id, vec[])),
        );
    }

    public function testEmptyWhereIntegerNotInRaw(): void {
        self::assertSame(
            self::USERS.' WHERE 1 = 1',
            self::sql(self::users()->whereIntegerNotInRaw(#id, vec[])),
        );
    }

    public function testBasicWhereNulls(): void {
        $builder = self::users()->whereNull(#bio);
        self::assertSame(
            self::USERS.' WHERE `bio` IS NULL',
            self::sql($builder),
        );
        self::assertSame(vec[], $builder->getBindings());
    }

    public function testBasicWhereNotNulls(): void {
        $builder = self::users()->whereNotNull(#bio);
        self::assertSame(
            self::USERS.' WHERE `bio` IS NOT NULL',
            self::sql($builder),
        );
    }

    public function testProvidingNullWithOperatorsBuildsCorrectly(): void {
        self::assertSame(
            self::USERS.' WHERE `bio` IS NULL',
            self::sql(self::users()->where(#bio, null)),
        );
        self::assertSame(
            self::USERS.' WHERE `bio` IS NOT NULL',
            self::sql(self::users()->where(#bio, null, Comparison::NE)),
        );
    }

    public function testBasicWhereColumn(): void {
        $builder = self::users()->whereColumn(#name, #email);
        self::assertSame(
            self::USERS.' WHERE `name` = `email`',
            self::sql($builder),
        );

        $builder = self::users()->whereColumn(#name, #email, Comparison::NE);
        self::assertSame(
            self::USERS.' WHERE `name` <> `email`',
            self::sql($builder),
        );
    }

    public function testRawWheres(): void {
        $builder = self::users()->whereRaw(Sql::raw('id = 1 or email = 2'));
        self::assertSame(
            self::USERS.' WHERE id = 1 or email = 2',
            self::sql($builder),
        );
    }

    public function testWhereLikeClauseSqlite(): void {
        $builder = self::users()->whereLike(#name, '1');
        self::assertSame(
            self::USERS.' WHERE `name` LIKE ?',
            self::sql($builder),
        );
        self::assertSame(vec['1'], $builder->getBindings());

        $builder = self::users()->whereLike(#name, '1', true);
        self::assertSame(
            self::USERS.' WHERE `name` GLOB ?',
            self::sql($builder),
        );
        self::assertSame(vec['1'], $builder->getBindings());

        $builder = self::users()->whereLike(#name, 'Hell* _orld?%', true);
        self::assertSame(
            self::USERS.' WHERE `name` GLOB ?',
            self::sql($builder),
        );
        self::assertSame(vec['Hell[*] ?orld[?]*'], $builder->getBindings());

        $builder = self::users()->whereNotLike(#name, '1');
        self::assertSame(
            self::USERS.' WHERE `name` NOT LIKE ?',
            self::sql($builder),
        );

        $builder = self::users()->whereNotLike(#name, '1', true);
        self::assertSame(
            self::USERS.' WHERE `name` NOT GLOB ?',
            self::sql($builder),
        );
    }

    public function testWhereLikeClauseMysql(): void {
        $builder = self::users(Dialect::MYSQL)->whereLike(#name, '1');
        self::assertSame(
            self::USERS.' WHERE `name` LIKE ?',
            self::sql($builder),
        );

        $builder = self::users(Dialect::MYSQL)->whereLike(#name, '1', true);
        self::assertSame(
            self::USERS.' WHERE `name` LIKE BINARY ?',
            self::sql($builder),
        );

        $builder = self::users(Dialect::MYSQL)->whereNotLike(#name, '1', true);
        self::assertSame(
            self::USERS.' WHERE `name` NOT LIKE BINARY ?',
            self::sql($builder),
        );
    }

    public function testWhereNullSafeEqualsSQLite(): void {
        $builder = self::users()->whereNullSafeEquals(#name, 'foo');
        self::assertSame(self::USERS.' WHERE `name` IS ?', self::sql($builder));
        self::assertSame(vec['foo'], $builder->getBindings());
    }

    public function testWhereNullSafeEqualsMySql(): void {
        $builder =
            self::users(Dialect::MYSQL)->whereNullSafeEquals(#name, 'foo');
        self::assertSame(
            self::USERS.' WHERE `name` <=> ?',
            self::sql($builder),
        );
    }

    public function testWhereNullSafeEquals(): void {
        // Laravel's base grammar compiles IS NOT DISTINCT FROM.
        self::assertSame(
            '`name` IS NOT DISTINCT FROM ?',
            (new BaseQueryGrammar())
                ->whereNullSafeEquals(
                    Sql::identifier('name'),
                    Sql::value('foo'),
                )
                ->text(),
        );
    }

    public function testWhereDateSqlite(): void {
        $builder = self::users()->whereDate(#name, '2015-12-21');
        self::assertSame(
            self::USERS." WHERE strftime('%Y-%m-%d', `name`) = ?",
            self::sql($builder),
        );
        self::assertSame(vec['2015-12-21'], $builder->getBindings());
    }

    public function testWhereDateMySql(): void {
        $builder = self::users(Dialect::MYSQL)->whereDate(#name, '2015-12-21');
        self::assertSame(
            self::USERS.' WHERE DATE(`name`) = ?',
            self::sql($builder),
        );
        $builder = self::users(Dialect::MYSQL)->whereYear(#name, 2015);
        self::assertSame(
            self::USERS.' WHERE YEAR(`name`) = ?',
            self::sql($builder),
        );
    }

    public function testWhereBinaryClauseMysql(): void {
        $builder = self::users(Dialect::MYSQL)->whereBinary(#name, 'foo');
        self::assertSame(
            self::USERS.' WHERE `name` = binary ?',
            self::sql($builder),
        );
        $builder = self::users(Dialect::MYSQL)->whereNotBinary(#name, 'foo');
        self::assertSame(
            self::USERS.' WHERE `name` != binary ?',
            self::sql($builder),
        );
    }

    public function testWhereBinaryClauseSqlite(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::users()->whereBinary(#name, 'foo'),
            'This database engine does not support binary comparison operations.',
        );
    }

    public function testWhereFulltextMySql(): void {
        $builder = self::users(Dialect::MYSQL)
            ->whereFullText(vec[Models\UsersFields::bio], 'Hello World');
        self::assertSame(
            self::USERS.
            ' WHERE MATCH (`users`.`bio`) AGAINST (? IN NATURAL LANGUAGE MODE)',
            self::sql($builder),
        );
        self::assertSame(vec['Hello World'], $builder->getBindings());
    }

    public function testWhereExists(): void {
        $builder = self::users()->whereExists(self::posts()->select(#id));
        self::assertSame(
            self::USERS.' WHERE EXISTS (SELECT `id` FROM `posts` WHERE 1 = 1)',
            self::sql($builder),
        );

        $builder = self::users()->whereNotExists(self::posts()->select(#id));
        self::assertSame(
            self::USERS.
            ' WHERE NOT EXISTS (SELECT `id` FROM `posts` WHERE 1 = 1)',
            self::sql($builder),
        );
    }

    public function testWhereSub(): void {
        $builder = self::users()->whereSub(
            #score,
            Comparison::GT,
            self::posts()->select(#id)->where(#title, 'foo'),
            'and',
        );
        self::assertSame(
            self::USERS.
            ' WHERE `score` > (SELECT `id` FROM `posts` WHERE `title` = ?)',
            self::sql($builder),
        );
        self::assertSame(vec['foo'], $builder->getBindings());
    }

    public function testWhereRowValues(): void {
        $builder = self::users()->whereRowValues(
            vec[Models\UsersFields::id, Models\UsersFields::score],
            Comparison::LT,
            vec[1, 2],
        );
        self::assertSame(
            self::USERS.' WHERE (`id`, `score`) < (?, ?)',
            self::sql($builder),
        );
        self::assertSame(vec[1, 2], $builder->getBindings());
    }

    public function testWhereRowValuesArityMismatch(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> self::users()->whereRowValues(
                vec[Models\UsersFields::id],
                Comparison::LT,
                vec[1, 2],
            ),
            'The number of columns must match the number of values',
        );
    }

    public function testHavings(): void {
        $builder =
            self::users()->groupBy(#email)->having(#score, 1, Comparison::GT);
        self::assertSame(
            self::USERS.' WHERE 1 = 1 GROUP BY `email` HAVING `score` > ?',
            self::sql($builder),
        );

        $builder = self::users()->groupBy(#email)
            ->having(#score, 1, Comparison::GT)
            ->orHaving(#score, 5, Comparison::LT);
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 GROUP BY `email` HAVING `score` > ? OR `score` < ?',
            self::sql($builder),
        );
        self::assertSame(vec[1, 5], $builder->getBindings());
    }

    public function testHavingBetweens(): void {
        $builder =
            self::users()->groupBy(#id)->havingBetween(#score, tuple(1, 2));
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 GROUP BY `id` HAVING `score` BETWEEN ? AND ?',
            self::sql($builder),
        );
        self::assertSame(vec[1, 2], $builder->getBindings());

        $builder =
            self::users()->groupBy(#id)->havingNotBetween(#score, tuple(1, 2));
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 GROUP BY `id` HAVING `score` NOT BETWEEN ? AND ?',
            self::sql($builder),
        );
    }

    public function testHavingNull(): void {
        $builder = self::users()->groupBy(#id)->havingNull(#bio);
        self::assertSame(
            self::USERS.' WHERE 1 = 1 GROUP BY `id` HAVING `bio` IS NULL',
            self::sql($builder),
        );

        $builder = self::users()->groupBy(#id)
            ->havingNull(#bio)
            ->orHavingNull(#email);
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 GROUP BY `id` HAVING `bio` IS NULL OR `email` IS NULL',
            self::sql($builder),
        );
    }

    public function testHavingNotNull(): void {
        $builder = self::users()->groupBy(#id)->havingNotNull(#bio);
        self::assertSame(
            self::USERS.' WHERE 1 = 1 GROUP BY `id` HAVING `bio` IS NOT NULL',
            self::sql($builder),
        );

        $builder = self::users()->groupBy(#id)
            ->havingNotNull(#bio)
            ->orHavingNotNull(#email);
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 GROUP BY `id` HAVING `bio` IS NOT NULL OR `email` IS NOT NULL',
            self::sql($builder),
        );
    }

    public function testNestedHavings(): void {
        $builder = self::users()->groupBy(#id)
            ->having(#email, 'foo')
            ->havingNested(
                $q ==> $q->having(#score, 1, Comparison::GT)
                    ->orHaving(#score, 5, Comparison::LT),
                'or',
            );
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 GROUP BY `id` HAVING `email` = ? OR (`score` > ? OR `score` < ?)',
            self::sql($builder),
        );
        self::assertSame(vec['foo', 1, 5], $builder->getBindings());
    }

    public function testInOrderOf(): void {
        $builder = self::users()->inOrderOf(
            #name,
            vec['active', 'pending', 'inactive'],
        );
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 ORDER BY CASE WHEN `name` = ? THEN 0 WHEN `name` = ? THEN 1 WHEN `name` = ? THEN 2 ELSE 3 END',
            self::sql($builder),
        );
        self::assertSame(
            vec['active', 'pending', 'inactive'],
            $builder->getBindings(),
        );
    }

    public function testInOrderOfWithExistingOrders(): void {
        $builder = self::users()->inOrderOf(#name, vec['active', 'pending'])
            ->orderBy(#email);
        self::assertSame(
            self::USERS.
            ' WHERE 1 = 1 ORDER BY `email` ASC, CASE WHEN `name` = ? THEN 0 WHEN `name` = ? THEN 1 ELSE 2 END',
            self::sql($builder),
        );
    }

    public function testInOrderOfWithEmptyValues(): void {
        self::assertSame(
            self::USERS.' WHERE 1 = 1',
            self::sql(self::users()->inOrderOf(#name, vec[])),
        );
    }

    public function testJoinsWithNestedConditions(): void {
        $builder = self::users()->select(#id)
            ->leftJoin(
                self::posts(),
                $j ==> $j->on(#id, #user_id)
                    ->whereNested(
                        $j ==> $j->where(#title, 'US')->orWhere(#rating, 1.0),
                    ),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` LEFT JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND (`posts`.`title` = ? OR `posts`.`rating` = ?) WHERE 1 = 1',
            self::sql($builder),
        );
        self::assertSame(vec['US', 1.0], $builder->getBindings());
    }

    public function testJoinWithNestedOnCondition(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $j ==> $j->on(#id, #user_id)
                    ->whereNested($j ==> $j->where(#id, 1)),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND (`posts`.`id` = ?) WHERE 1 = 1',
            self::sql($builder),
        );
        self::assertSame(vec[1], $builder->getBindings());
    }

    public function testJoinsWithAdvancedConditions(): void {
        // A JoinClause is a builder over the joined table, so every where
        // clause applies to the ON conditions.
        $builder = self::users()->select(#id)
            ->leftJoin(
                self::posts(),
                $j ==> $j->on(#id, #user_id)
                    ->whereBetween(#rating, tuple(1.0, 5.0))
                    ->whereIn(#title, vec['a', 'b'])
                    ->whereColumn(#id, #user_id, Comparison::NE)
                    ->orOn(#score, #id),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` LEFT JOIN `posts` ON `users`.`id` = `posts`.`user_id` AND `posts`.`rating` BETWEEN ? AND ? AND `posts`.`title` IN (?, ?) AND `posts`.`id` <> `posts`.`user_id` OR `users`.`score` = `posts`.`id` WHERE 1 = 1',
            self::sql($builder),
        );
        self::assertSame(vec[1.0, 5.0, 'a', 'b'], $builder->getBindings());
    }

    public function testJoinOnWithOrBoolean(): void {
        $builder = self::users()->select(#id)
            ->join(
                self::posts(),
                $j ==> $j->on(#id, #user_id)
                    ->on(#score, #id, Comparison::GT, 'or'),
            );
        self::assertSame(
            'SELECT `users`.`id` FROM `users` INNER JOIN `posts` ON `users`.`id` = `posts`.`user_id` OR `users`.`score` > `posts`.`id` WHERE 1 = 1',
            self::sql($builder),
        );
    }

    public function testUpdateMethod(): void {
        $sql = (new MySqlGrammar())->compileUpdate(shape(
            'table' => 'users',
            'values' => dict['email' => 'foo', 'name' => 'bar'],
            'joins' => vec[],
            'where' => Sql::identifier('id')->then(Sql::raw(' = '))
                ->then(Sql::value(1)),
            'orders' => vec[Sql::identifier('foo')->then(Sql::raw(' DESC'))],
            'limit' => 5,
            'rowids' => Sql::raw(''),
        ));
        self::assertSame(
            'UPDATE `users` SET `email` = ?, `name` = ? WHERE `id` = ? ORDER BY `foo` DESC LIMIT ?',
            $sql->text(),
        );
        self::assertSame(vec['foo', 'bar', 1, 5], $sql->bindings());
    }

    public function testUpdateMethodWithJoinsOnSQLite(): void {
        $sql = (new SQLiteGrammar())->compileUpdate(shape(
            'table' => 'users',
            'values' => dict['email' => 'foo'],
            'joins' => vec[Sql::raw(
                'INNER JOIN `orders` ON `users`.`id` = `orders`.`user_id`',
            )],
            'where' => Sql::raw('1 = 1'),
            'rowids' => Sql::raw('SELECT `users`.`rowid` FROM `users`'),
        ));
        self::assertSame(
            'UPDATE `users` SET `email` = ? WHERE `rowid` IN (SELECT `users`.`rowid` FROM `users`)',
            $sql->text(),
        );
    }

    public function testUpdateMethodWithJoinsOnMySql(): void {
        $sql = (new MySqlGrammar())->compileUpdate(shape(
            'table' => 'users',
            'values' => dict['email' => 'foo'],
            'joins' => vec[Sql::raw(
                'INNER JOIN `orders` ON `users`.`id` = `orders`.`user_id`',
            )],
            'where' => Sql::column('users', 'id')->then(Sql::raw(' = '))
                ->then(Sql::value(1)),
            'rowids' => Sql::raw(''),
        ));
        self::assertSame(
            'UPDATE `users` INNER JOIN `orders` ON `users`.`id` = `orders`.`user_id` SET `email` = ? WHERE `users`.`id` = ?',
            $sql->text(),
        );
    }

    public function testMySqlUpdateWrappingJson(): void {
        $sql = (new MySqlGrammar())->compileUpdate(shape(
            'table' => 'users',
            'values' => dict[
                'name->first_name' => 'John',
                'name->last_name' => 'Doe',
            ],
            'joins' => vec[],
            'where' => Sql::identifier('active')->then(Sql::raw(' = '))
                ->then(Sql::value(1)),
            'rowids' => Sql::raw(''),
        ));
        self::assertSame(
            'UPDATE `users` SET `name` = json_set(`name`, \'$."first_name"\', ?), `name` = json_set(`name`, \'$."last_name"\', ?) WHERE `active` = ?',
            $sql->text(),
        );
        self::assertSame(vec['John', 'Doe', 1], $sql->bindings());
    }

    public function testSQLiteUpdateWrappingNestedJson(): void {
        $sql = (new SQLiteGrammar())->compileUpdate(shape(
            'table' => 'users',
            'values' => dict[
                'meta->name->first_name' => 'John',
                'meta->name->last_name' => 'Doe',
                'active' => 1,
            ],
            'joins' => vec[],
            'where' => Sql::raw('1 = 1'),
            'rowids' => Sql::raw(''),
        ));
        self::assertSame(
            'UPDATE `users` SET `active` = ?, `meta` = json_patch(ifnull(`meta`, json(\'{}\')), json(?)) WHERE 1 = 1',
            $sql->text(),
        );
        self::assertSame(
            vec[1, '{"name":{"first_name":"John","last_name":"Doe"}}'],
            $sql->bindings(),
        );
    }

    public function testDeleteMethod(): void {
        $where = Sql::identifier('email')->then(Sql::raw(' = '))
            ->then(Sql::value('foo'));
        self::assertSame(
            'DELETE FROM `users` WHERE `email` = ? ORDER BY `id` ASC LIMIT ?',
            (new MySqlGrammar())->compileDelete(shape(
                'table' => 'users',
                'joins' => vec[],
                'where' => $where,
                'orders' => vec[Sql::identifier('id')->then(Sql::raw(' ASC'))],
                'limit' => 1,
            ))
                ->text(),
        );
        self::assertSame(
            'DELETE FROM `users` WHERE `email` = ?',
            (new SQLiteGrammar())->compileDelete(shape(
                'table' => 'users',
                'joins' => vec[],
                'where' => $where,
            ))
                ->text(),
        );
    }

    public function testDeleteWithJoinMethod(): void {
        $join =
            Sql::raw('INNER JOIN `contacts` ON `users`.`id` = `contacts`.`id`');
        $where = Sql::identifier('email')->then(Sql::raw(' = '))
            ->then(Sql::value('foo'));
        self::assertSame(
            'DELETE `users` FROM `users` INNER JOIN `contacts` ON `users`.`id` = `contacts`.`id` WHERE `email` = ?',
            (new MySqlGrammar())->compileDelete(shape(
                'table' => 'users',
                'joins' => vec[$join],
                'where' => $where,
            ))
                ->text(),
        );
        self::assertSame(
            'DELETE `a` FROM `users` AS `a` INNER JOIN `contacts` ON `users`.`id` = `contacts`.`id` WHERE `email` = ?',
            (new MySqlGrammar())->compileDelete(shape(
                'table' => 'users',
                'alias' => 'a',
                'joins' => vec[$join],
                'where' => $where,
            ))
                ->text(),
        );
        self::assertSame(
            'DELETE FROM `users` WHERE `rowid` IN (SELECT `users`.`rowid` FROM `users`)',
            (new SQLiteGrammar())->compileDelete(shape(
                'table' => 'users',
                'joins' => vec[$join],
                'where' => $where,
                'rowids' => Sql::raw('SELECT `users`.`rowid` FROM `users`'),
            ))
                ->text(),
        );
    }

    public function testUpsertMethod(): void {
        $values = vec[
            dict['email' => 'foo', 'name' => 'bar'],
            dict['email' => 'foo2', 'name' => 'bar2'],
        ];
        $sql = (new MySqlGrammar())
            ->compileUpsert(
                'users',
                $values,
                vec['email'],
                vec['email', 'name'],
            );
        self::assertSame(
            'INSERT INTO `users` (`email`, `name`) VALUES (?, ?), (?, ?) ON DUPLICATE KEY UPDATE `email` = VALUES(`email`), `name` = VALUES(`name`)',
            $sql->text(),
        );
        self::assertSame(vec['foo', 'bar', 'foo2', 'bar2'], $sql->bindings());

        $sql = (new SQLiteGrammar())
            ->compileUpsert(
                'users',
                $values,
                vec['email'],
                vec['email', 'name'],
            );
        self::assertSame(
            'INSERT INTO `users` (`email`, `name`) VALUES (?, ?), (?, ?) ON CONFLICT (`email`) DO UPDATE SET `email` = `excluded`.`email`, `name` = `excluded`.`name`',
            $sql->text(),
        );
    }

    public function testUpdateOrdersAndLimitsOnMySql(): void {
        $executor =
            new RecordingExecutor(Dialect::MYSQL, vec[dict['1' => 1]], 1);
        \HH\Asio\join(
            Models\Users::query($executor)
                ->where(#id, 1)
                ->updateOrInsert(
                    shape(
                        'id' => 1,
                        'name' => 'Taylor',
                        'email' => 'taylor@example.com',
                    ),
                    shape('score' => 5),
                ),
        );
        self::assertSame(
            'UPDATE `users` SET `score` = ? WHERE `id` = ? AND `id` = ? AND `name` = ? AND `email` = ? LIMIT ?',
            $executor->statements[1],
        );
    }

    public function testCompileAggregate(): void {
        self::assertSame(
            'SELECT COUNT(*) AS `aggregate`',
            (new SQLiteGrammar())->compileAggregate('count', vec[])->text(),
        );
        self::assertSame(
            'SELECT COUNT(DISTINCT `name`) AS `aggregate`',
            (new SQLiteGrammar())
                ->compileAggregate('count', vec[Sql::identifier('name')], true)
                ->text(),
        );
    }

    public function testCompileExists(): void {
        self::assertSame(
            'SELECT EXISTS(SELECT 1) AS `exists`',
            (new SQLiteGrammar())->compileExists(Sql::raw('SELECT 1'))->text(),
        );
    }

    public function testThreadCount(): void {
        self::assertNull((new SQLiteGrammar())->compileThreadCount());
        self::assertSame(
            'SELECT variable_value AS `Value` FROM performance_schema.session_status WHERE variable_name = ?',
            (new MySqlGrammar())->compileThreadCount()?->text(),
        );
    }

    public function testOperators(): void {
        self::assertSame(
            vec['sounds like'],
            (new MySqlGrammar())->getOperators(),
        );
        self::assertSame(vec[], (new MySqlGrammar())->getBitwiseOperators());
    }

    public function testNestedWheres(): void {
        // Laravel's where(Closure) adds the closure's query through
        // addNestedWhereQuery(); here the group is another query.
        $builder = self::users()->where(#email, 'foo')
            ->addNestedWhereQuery(
                self::users()->where(#name, 'bar')->where(#score, 25),
                'or',
            );
        self::assertSame(
            self::USERS.
            ' WHERE ((`email` = ?) OR ((`name` = ? AND `score` = ?)))',
            self::sql($builder),
        );
        self::assertSame(vec['foo', 'bar', 25], $builder->getBindings());
    }

    public function testNestedHavingBindings(): void {
        $builder = self::users()->having(#email, 'foo')
            ->addNestedHavingQuery(self::users()->having(#name, 'bar'));
        self::assertSame(vec['foo', 'bar'], $builder->getBindings());
        self::assertSame(
            self::USERS.' WHERE 1 = 1 HAVING `email` = ? AND (`name` = ?)',
            self::sql($builder),
        );
    }

    public function testAddWhereExistsQuery(): void {
        $builder = self::users()->addWhereExistsQuery(
            self::posts()->select(#id),
            'and',
            true,
        );
        self::assertSame(
            self::USERS.
            ' WHERE NOT EXISTS (SELECT `id` FROM `posts` WHERE 1 = 1)',
            self::sql($builder),
        );
    }

    public function testCloneWithout(): void {
        $builder = self::users()->select(#email)
            ->where(#email, 'foo')
            ->orderBy(#email)
            ->limit(5);
        $clone = $builder->cloneWithout(vec['orders', 'limit', 'wheres']);
        self::assertSame(
            'SELECT `email` FROM `users` WHERE `email` = ? ORDER BY `email` ASC LIMIT ?',
            self::sql($builder),
        );
        self::assertSame(
            'SELECT `email` FROM `users` WHERE 1 = 1',
            self::sql($clone),
        );
    }

    public function testWhereVectorSimilarToThrowsOnUnsupportedGrammar(): void {
        self::assertThrows(
            \RuntimeException::class,
            () ==> self::users(Dialect::MYSQL)
                ->whereVectorSimilarTo(#bio, vec[1.0, 2.0, 3.0]),
            'Vector distance queries are only supported by Postgres and MariaDB.',
        );
    }

    public function testVectorDistanceOnMariaDb(): void {
        $sql = (new MariaDbGrammar())->compileVectorDistanceExpression(
            Sql::identifier('embedding'),
            Sql::value('[1,2,3]'),
        );
        self::assertSame(
            'vec_distance_cosine(`embedding`, vec_fromtext(?))',
            $sql->text(),
        );
        self::assertSame(vec['[1,2,3]'], $sql->bindings());
        self::assertTrue((new MariaDbGrammar())->supportsVectorDistance());
        self::assertFalse((new MySqlGrammar())->supportsVectorDistance());
    }

    private static function sql<TFields>(
        \Illuminate\Database\Query\Builder<TFields> $builder,
    ): string {
        return $builder->toSql()->text();
    }

    private static function users(
        Dialect $dialect = Dialect::SQLITE,
    ): Models\UsersQuery {
        return Models\Users::query(new RecordingExecutor($dialect));
    }

    private static function posts(): Models\PostsQuery {
        return Models\Posts::query(new RecordingExecutor(Dialect::SQLITE));
    }
}

<<__EntryPoint>>
async function database_query_builder_clauses_test(): Awaitable<void> {
    await (new DatabaseQueryBuilderClausesTest())->run();
}
