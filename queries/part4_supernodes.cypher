// Частина 4. Виявлення супервузлів.

// Запит 1. Пошук супервузлів: вузлів з аномально великою кількістю
// ребер, де рахунок іде на тисячі. Відбираємо всі вузли
// зі ступенем від 1000.
MATCH (n)
WITH labels(n)[0] AS label, n, COUNT { (n)--() } AS degree
WHERE degree >= 1000
RETURN label,
       CASE WHEN n:Movie THEN n.title
            WHEN n:User  THEN 'User ' + toString(n.userId)
            ELSE n.name END AS node,
       degree
ORDER BY degree DESC;

// Запит 2. Середній ступінь по кожному лейблу — фон, на якому видно,
// наскільки супервузли аномальні відносно типового вузла свого типу.
MATCH (n)
WITH labels(n)[0] AS label, COUNT { (n)--() } AS d
RETURN label, count(*) AS nodes, round(avg(d)) AS avgDegree, max(d) AS maxDegree
ORDER BY label;

// Запит 3. Ступені всіх жанрових вузлів (підказка завдання:
// чи супервузли вони?).
MATCH (g:Genre)
WITH g, COUNT { (g)--() } AS degree
RETURN g.name AS genre, degree
ORDER BY degree DESC;

// Запит 4. Стратегія — денормалізація: агрегат зберігається
// як властивість вузла. Рахуємо кількість оцінок кожного фільму
// один раз і зберігаємо у ratingsCount — далі фільтри по популярності
// читають одне число замість обходу тисяч ребер.
MATCH (m:Movie)
WITH m, COUNT { (m)<-[:RATED]-() } AS c
SET m.ratingsCount = c;
