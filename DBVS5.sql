USE RRT;
GO

-- 1. ar visų asmenų el. paštai įvesti teisingai - ar įvestas, ar normalus formatas, ar domenas yra Domenas lentelėj, ar prieš @ yra vardas.pavarde
USE RRT;
GO
SELECT asmensID, vardas, pavarde, elPastas,
       CASE
           WHEN elPastas IS NULL OR elPastas = '' THEN N'Neįvestas'
           WHEN elPastas NOT LIKE '%_@_%._%' OR elPastas LIKE '%@%@%'
                OR elPastas LIKE '% %' OR elPastas LIKE '%..%' OR elPastas LIKE '%''%'
                THEN N'Neteisingas formatas'
           WHEN SUBSTRING(elPastas, CHARINDEX('@', elPastas) + 1, 50) NOT IN (SELECT pavadinimas FROM Domenas)
                THEN N'Nežinomas domenas'
           WHEN LEFT(elPastas, CHARINDEX('@', elPastas) - 1) <> LOWER(RTRIM(vardas)) + '.' + LOWER(RTRIM(pavarde))
                THEN N'Neatitinka vardas.pavarde'
           ELSE N'Korektiškas'
       END AS busena
INTO #pastu_tikrinimas
FROM Asmuo;

-- blogi viršuj
SELECT * FROM #pastu_tikrinimas
ORDER BY CASE WHEN busena = N'Korektiškas' THEN 1 ELSE 0 END, asmensID;

-- kiek kokių
SELECT busena, COUNT(*) AS kiekis
FROM #pastu_tikrinimas
GROUP BY busena
ORDER BY kiekis DESC;

DROP TABLE #pastu_tikrinimas;
GO


-- 2.populiariausi el. paštai
USE RRT;
GO
SELECT SUBSTRING(elPastas, CHARINDEX('@', elPastas) + 1, 50) AS teikejas,
       COUNT(*) AS asmenu_sk,
       CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER () AS DECIMAL(5, 2)) AS procentai
FROM Asmuo
WHERE elPastas LIKE '%@%'
GROUP BY SUBSTRING(elPastas, CHARINDEX('@', elPastas) + 1, 50)
ORDER BY asmenu_sk DESC;
GO


-- 3. view: kiekvieno abonento bendras pokalbių laikas
-- pokalbiai = paslaugos 1 (LT), 4 (užsienis), 6 (vaizdo skambutis)
USE RRT;
GO
DROP VIEW IF EXISTS v_PokalbiuLaikas;
GO
CREATE VIEW v_PokalbiuLaikas AS
SELECT a.abonentoID,
       a.numeris,
       asm.vardas + ' ' + asm.pavarde AS abonentas,
       COUNT(r.abonentoID) AS pokalbiu_sk,
       ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) AS trukme_sek,
       CONCAT(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) / 3600, ':',
              RIGHT('0' + CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) % 3600 / 60 AS VARCHAR(2)), 2), ':',
              RIGHT('0' + CAST(ISNULL(SUM(DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga)), 0) % 60 AS VARCHAR(2)), 2)) AS trukme
FROM Abonentas a
JOIN Asmuo asm       ON asm.asmensID = a.asmensID
LEFT JOIN RysysP2P r ON r.abonentoID = a.abonentoID AND r.paslaugosID IN (1, 4, 6)
GROUP BY a.abonentoID, a.numeris, asm.vardas, asm.pavarde;
GO
SELECT TOP 20 * FROM v_PokalbiuLaikas ORDER BY trukme_sek DESC;
GO


-- 4. view: kiekvieno asmens ilgiausias pokalbis ir kam skambino
-- jei numeris priklauso kitam abonentui, parodau ir jo vardą
USE RRT;
GO
DROP VIEW IF EXISTS v_IlgiausiasPokalbis;
GO
CREATE VIEW v_IlgiausiasPokalbis AS
SELECT t.asmensID,
       t.asmuo,
       t.trukme_sek,
       CONCAT(t.trukme_sek / 3600, ':',
              RIGHT('0' + CAST(t.trukme_sek % 3600 / 60 AS VARCHAR(2)), 2), ':',
              RIGHT('0' + CAST(t.trukme_sek % 60 AS VARCHAR(2)), 2)) AS trukme,
       t.rysioPradzia AS kada,
       t.adresatoNumeris AS kam_skambino,
       y.adresatas
FROM (
    SELECT asm.asmensID,
           asm.vardas + ' ' + asm.pavarde AS asmuo,
           r.adresatoNumeris,
           r.rysioPradzia,
           DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga) AS trukme_sek,
           ROW_NUMBER() OVER (PARTITION BY asm.asmensID
                              ORDER BY DATEDIFF(SECOND, r.rysioPradzia, r.rysioPabaiga) DESC) AS nr
    FROM RysysP2P r
    JOIN Abonentas a ON a.abonentoID = r.abonentoID
    JOIN Asmuo asm   ON asm.asmensID = a.asmensID
    WHERE r.paslaugosID IN (1, 4, 6)
) t
OUTER APPLY (
    SELECT TOP 1 x.vardas + ' ' + x.pavarde AS adresatas
    FROM Abonentas b
    JOIN Asmuo x ON x.asmensID = b.asmensID
    WHERE RTRIM(b.numeris) = RTRIM(t.adresatoNumeris)
) y
WHERE t.nr = 1;
GO
SELECT TOP 20 * FROM v_IlgiausiasPokalbis ORDER BY trukme_sek DESC;
GO


-- 5. abonentai, kurie daugiausia išnaudojo interneto
USE RRT;
GO
DROP VIEW IF EXISTS v_DaugiausiaInterneto;
GO
CREATE VIEW v_DaugiausiaInterneto AS
SELECT operatorius, abonentoID, numeris, abonentas, viso_MB
FROM (
    SELECT RTRIM(o.operatoriausPavadinimas) AS operatorius,
           a.abonentoID,
           a.numeris,
           asm.vardas + ' ' + asm.pavarde AS abonentas,
           SUM(ri.kiekisMB) AS viso_MB,
           ROW_NUMBER() OVER (PARTITION BY o.operatoriausID ORDER BY SUM(ri.kiekisMB) DESC) AS nr
    FROM RysysInternetu ri
    JOIN Abonentas a   ON a.abonentoID = ri.abonentoID
    JOIN Asmuo asm     ON asm.asmensID = a.asmensID
    JOIN Planas p      ON p.planoID = a.planoID
    JOIN Operatorius o ON o.operatoriausID = p.operatoriausID
    GROUP BY o.operatoriausID, o.operatoriausPavadinimas, a.abonentoID, a.numeris, asm.vardas, asm.pavarde
) t
WHERE nr = 1;
GO
SELECT * FROM v_DaugiausiaInterneto ORDER BY viso_MB DESC;
GO


-- 6. funkcija: kiek reikia mokėt už mėnesio vietinius skambučius (paslauga 1)
-- minutės apvalinamos į viršų kiekvienam skambučiui, atimu plano nemokamas minutes (Lengvata),
-- likusias dauginu iš plano minutės kainos (PlanoRinkinys)
USE RRT;
GO
DROP FUNCTION IF EXISTS dbo.fn_VietiniaiSkambuciai;
GO
CREATE FUNCTION dbo.fn_VietiniaiSkambuciai (@abonentoID INT, @metai INT, @menuo INT)
RETURNS DECIMAL(10, 2)
AS
BEGIN
    DECLARE @planoID INT, @rinkinioID INT, @minKaina DECIMAL(10, 2), @minutes INT, @nemokamos INT;

    SELECT @planoID = planoID FROM Abonentas WHERE abonentoID = @abonentoID;

    SELECT @rinkinioID = rinkinioID, @minKaina = kaina
    FROM PlanoRinkinys
    WHERE planoID = @planoID AND paslaugosID = 1;

    SELECT @minutes = ISNULL(SUM(CEILING(DATEDIFF(SECOND, rysioPradzia, rysioPabaiga) / 60.0)), 0)
    FROM RysysP2P
    WHERE abonentoID = @abonentoID
      AND paslaugosID = 1
      AND YEAR(rysioPradzia) = @metai
      AND MONTH(rysioPradzia) = @menuo;

    SELECT @nemokamos = ISNULL(SUM(kiekis), 0) FROM Lengvata WHERE rinkinioID = @rinkinioID;

    RETURN CASE WHEN @minutes > @nemokamos
                THEN (@minutes - @nemokamos) * ISNULL(@minKaina, 0)
                ELSE 0 END;
END;
GO
-- pvz. abonentas 1, 2025 vasaris
SELECT dbo.fn_VietiniaiSkambuciai(1, 2025, 2) AS moketi_uz_vietinius;

-- ir keliems abonentams iš karto
SELECT TOP 10 abonentoID, numeris, dbo.fn_VietiniaiSkambuciai(abonentoID, 2025, 2) AS moketi_uz_vietinius
FROM Abonentas
ORDER BY moketi_uz_vietinius DESC;
GO


-- 7. funkcija: abonentai, kurie tą mėnesį bendravo vienas su kitu į abi puses
-- (A skambino/rašė SMS B ir B skambino/rašė SMS A)
-- adresato numerį lyginu su Abonentas.numeris
USE RRT;
GO
DROP FUNCTION IF EXISTS dbo.fn_TarpusavioBendravimas;
GO
CREATE FUNCTION dbo.fn_TarpusavioBendravimas (@metai INT, @menuo INT)
RETURNS TABLE
AS
RETURN
WITH kontaktai AS (
    SELECT DISTINCT r.abonentoID AS kas, b.abonentoID AS kam
    FROM RysysP2P r
    JOIN Abonentas b
      ON RTRIM(b.numeris) = RTRIM(r.adresatoNumeris)
     AND r.rysioPradzia >= b.sutartiesPradzia
     AND (b.sutartiesPabaiga IS NULL OR r.rysioPradzia < DATEADD(DAY, 1, b.sutartiesPabaiga))
    WHERE r.paslaugosID IN (1, 2, 4, 5, 6)      -- skambučiai ir SMS
      AND YEAR(r.rysioPradzia) = @metai
      AND MONTH(r.rysioPradzia) = @menuo
      AND r.abonentoID <> b.abonentoID
)
SELECT k1.kas AS abonentas1,
       a1.numeris AS numeris1,
       x1.vardas + ' ' + x1.pavarde AS vardas1,
       k1.kam AS abonentas2,
       a2.numeris AS numeris2,
       x2.vardas + ' ' + x2.pavarde AS vardas2
FROM kontaktai k1
JOIN kontaktai k2 ON k2.kas = k1.kam AND k2.kam = k1.kas
JOIN Abonentas a1 ON a1.abonentoID = k1.kas
JOIN Asmuo x1     ON x1.asmensID = a1.asmensID
JOIN Abonentas a2 ON a2.abonentoID = k1.kam
JOIN Asmuo x2     ON x2.asmensID = a2.asmensID
WHERE k1.kas < k1.kam;                           -- kad pora nesikartotų du kartus
GO
-- pvz. 2025 spalis
SELECT * FROM dbo.fn_TarpusavioBendravimas(2025, 10);
GO
