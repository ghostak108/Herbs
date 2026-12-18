FeatureScript 3149;
import(path : "onshape/std/common.fs", version : "3149.0");

/*
 * Pumpenhalterung (Tauchpumpe im Wasserbehaelter)
 * Einheit mm, Ursprung = Mitte der Bodenplatte, z = 0 Unterseite.
 * Bodenplatte mit Laschen (Kabelbinder-Schlitze), Seitenwaende, Stirnwaende mit U-Ausschnitt,
 * Ansaugloch. Muss durch die Behaelteroeffnung D = 80 mm passen (Warnung bei Diagonale > 78 mm).
 * Stand 2026-12-13: opBoolean-Schluessel "operationType" , eigene Standardwerte je Parameter.
 */

function quader(context is Context, id is Id, a is Vector, b is Vector)
{
    fCuboid(context, id, { "corner1" : a, "corner2" : b });
}

function neueKoerper(start is array) returns Query
{
    return qSubtraction(qAllNonMeshSolidBodies(), qUnion(start));
}

const B_PUMPL = { (millimeter) : [5, 50, 300] } as LengthBoundSpec;
const B_PUMPW = { (millimeter) : [5, 35, 300] } as LengthBoundSpec;
const B_PUMPH = { (millimeter) : [5, 40, 300] } as LengthBoundSpec;
const B_CLR = { (millimeter) : [0, 0.6, 10] } as LengthBoundSpec;
const B_WALL = { (millimeter) : [0.8, 2.5, 10] } as LengthBoundSpec;
const B_BASET = { (millimeter) : [0.8, 3, 10] } as LengthBoundSpec;
const B_TAB = { (millimeter) : [0, 5, 30] } as LengthBoundSpec;
const B_NOTCHW = { (millimeter) : [0, 14, 100] } as LengthBoundSpec;
const B_INTAKER = { (millimeter) : [0, 10, 50] } as LengthBoundSpec;

annotation { "Feature Type Name" : "Pumpenhalterung" }
export const pumpenHalterung = defineFeature(function(context is Context, id is Id, definition is map)
    precondition
    {
        annotation { "Name" : "Pumpe Laenge X" }
        isLength(definition.pumpL, B_PUMPL);

        annotation { "Name" : "Pumpe Breite Y" }
        isLength(definition.pumpW, B_PUMPW);

        annotation { "Name" : "Pumpe Hoehe Z" }
        isLength(definition.pumpH, B_PUMPH);

        annotation { "Name" : "Spiel rundum" }
        isLength(definition.clr, B_CLR);

        annotation { "Name" : "Wandstaerke" }
        isLength(definition.wall, B_WALL);

        annotation { "Name" : "Bodenstaerke" }
        isLength(definition.baseT, B_BASET);

        annotation { "Name" : "Lasche Breite je Seite" }
        isLength(definition.tab, B_TAB);

        annotation { "Name" : "Breite Ausschnitt Stirnwand" }
        isLength(definition.notchW, B_NOTCHW);

        annotation { "Name" : "Radius Ansaugloch" }
        isLength(definition.intakeR, B_INTAKER);
    }
    {
        const start = evaluateQuery(context, qAllNonMeshSolidBodies());

        const ix = definition.pumpL + 2 * definition.clr;
        const iy = definition.pumpW + 2 * definition.clr;
        const ox = ix + 2 * definition.wall;
        const oy = iy + 2 * definition.wall;
        const wh = 0.6 * definition.pumpH;
        const bt = definition.baseT;
        const tab = definition.tab;
        const z0 = 0 * millimeter;
        const mm1 = 1 * millimeter;

        const diag = sqrt((ox / millimeter) ^ 2 + ((oy + 2 * tab) / millimeter) ^ 2);
        if (diag > 78)
        {
            reportFeatureWarning(context, id, "Bodenplatten-Diagonale " ~ toString(roundToPrecision(diag, 1)) ~ " mm > 78 mm: passt evtl. nicht durch die 80-mm-Oeffnung.");
        }

        quader(context, id + "base", vector(-ox / 2, -oy / 2 - tab, z0), vector(ox / 2, oy / 2 + tab, bt));
        quader(context, id + "wallL", vector(-ox / 2, -oy / 2, bt), vector(ox / 2, -iy / 2, bt + wh));
        quader(context, id + "wallR", vector(-ox / 2, iy / 2, bt), vector(ox / 2, oy / 2, bt + wh));
        quader(context, id + "endL", vector(-ox / 2, -iy / 2, bt), vector(-ix / 2, iy / 2, bt + wh));
        quader(context, id + "endR", vector(ix / 2, -iy / 2, bt), vector(ox / 2, iy / 2, bt + wh));
        opBoolean(context, id + "union", { "tools" : neueKoerper(start), "operationType" : BooleanOperationType.UNION });

        const main = evaluateQuery(context, neueKoerper(start));
        const known = concatenateArrays([start, main]);

        quader(context, id + "notch",
            vector(-ox / 2 - mm1, -definition.notchW / 2, bt + 6 * millimeter),
            vector(ox / 2 + mm1, definition.notchW / 2, bt + wh + mm1));
        fCylinder(context, id + "intake", {
                    "bottomCenter" : vector(z0, z0, -mm1),
                    "topCenter" : vector(z0, z0, bt + mm1),
                    "radius" : definition.intakeR
                });
        var n = 0;
        for (var sx in [-1, 1])
        {
            for (var sy in [-1, 1])
            {
                const cx = sx * definition.pumpL / 4;
                const cy = sy * (oy / 2 + tab / 2);
                quader(context, id + ("slot" ~ toString(n)),
                    vector(cx - 1.75 * millimeter, cy - mm1, -mm1),
                    vector(cx + 1.75 * millimeter, cy + mm1, bt + mm1));
                n += 1;
            }
        }
        opBoolean(context, id + "cut", {
                    "targets" : qUnion(main),
                    "tools" : neueKoerper(known),
                    "operationType" : BooleanOperationType.SUBTRACTION
                });
    }, {
            pumpL : 50 * millimeter,
            pumpW : 35 * millimeter,
            pumpH : 40 * millimeter,
            clr : 0.6 * millimeter,
            wall : 2.5 * millimeter,
            baseT : 3 * millimeter,
            tab : 5 * millimeter,
            notchW : 14 * millimeter,
            intakeR : 10 * millimeter
        });
