FeatureScript 3149;
import(path : "onshape/std/common.fs", version : "3149.0");

/*
 * ESP32-Gehaeuse (Aussenmontage am Behaelter) mit Deckel. Einheit mm.
 * Standard: ESP32 DevKit (30 Pin), Platine ca. 51,5 x 28,3 mm.
 * Rueckseite (-Y) mit Sattel fuer die Behaelter-Aussenwand (tankR = 80 mm), 2 Kabelbinder-Kanaele.
 * Deckel liegt als zweiter Koerper daneben (+Y), 4 Schrauben M3.
 * Ursprung: Mitte des Gehaeusebodens, z = 0 Unterseite.
 * Stand 2026-12-13: opBoolean-Schluessel "operationType", Schraubdome 0,5 mm in die Wand (vorher tangential -> non-manifold).
 */

function quader(context is Context, id is Id, a is Vector, b is Vector)
{
    fCuboid(context, id, { "corner1" : a, "corner2" : b });
}

function zyl(context is Context, id is Id, a is Vector, b is Vector, r is ValueWithUnits)
{
    fCylinder(context, id, { "bottomCenter" : a, "topCenter" : b, "radius" : r });
}

function neueKoerper(known is array) returns Query
{
    return qSubtraction(qAllNonMeshSolidBodies(), qUnion(known));
}

const B_BOARDL = { (millimeter) : [10, 51.5, 200] } as LengthBoundSpec;
const B_BOARDW = { (millimeter) : [10, 28.3, 200] } as LengthBoundSpec;
const B_CLR = { (millimeter) : [0, 1.2, 10] } as LengthBoundSpec;
const B_WALL = { (millimeter) : [0.8, 2, 10] } as LengthBoundSpec;
const B_DEPTH = { (millimeter) : [5, 18, 100] } as LengthBoundSpec;
const B_BOSSSPACE = { (millimeter) : [4, 8, 30] } as LengthBoundSpec;
const B_LIDT = { (millimeter) : [0.8, 2.5, 10] } as LengthBoundSpec;
const B_TANKR = { (millimeter) : [40, 80, 1000] } as LengthBoundSpec;

annotation { "Feature Type Name" : "ESP32 Gehaeuse" }
export const esp32Gehaeuse = defineFeature(function(context is Context, id is Id, definition is map)
    precondition
    {
        annotation { "Name" : "Platine Laenge X" }
        isLength(definition.boardL, B_BOARDL);

        annotation { "Name" : "Platine Breite Y" }
        isLength(definition.boardW, B_BOARDW);

        annotation { "Name" : "Spiel rundum" }
        isLength(definition.clr, B_CLR);

        annotation { "Name" : "Wandstaerke" }
        isLength(definition.wall, B_WALL);

        annotation { "Name" : "Innenhoehe" }
        isLength(definition.depth, B_DEPTH);

        annotation { "Name" : "Platz fuer Schrauben je Stirnseite" }
        isLength(definition.bossSpace, B_BOSSSPACE);

        annotation { "Name" : "Deckelstaerke" }
        isLength(definition.lidT, B_LIDT);

        annotation { "Name" : "Behaelter Aussenradius Sattel" }
        isLength(definition.tankR, B_TANKR);
    }
    {
        const start = evaluateQuery(context, qAllNonMeshSolidBodies());
        const z0 = 0 * millimeter;
        const mm1 = 1 * millimeter;

        const ix = definition.boardL + 2 * definition.clr + 2 * definition.bossSpace;
        const iy = definition.boardW + 2 * definition.clr;
        const ox = ix + 2 * definition.wall;
        const oy = iy + 2 * definition.wall;
        const w = definition.wall;
        const H = w + definition.depth;
        const R = definition.tankR;
        const bx = ix / 2 - 4.5 * millimeter; // Schraubdom-Mitte X
        const by = iy / 2 - 3 * millimeter;   // Schraubdom-Mitte Y (Dom R 3,5 ragt 0,5 mm in die Wand)

        if (R <= ox / 2)
        {
            throw regenError("Behaelter-Radius muss groesser als die halbe Gehaeuselaenge sein.");
        }
        const sag = R - sqrt((R / millimeter) ^ 2 - (ox / 2 / millimeter) ^ 2) * millimeter;

        // Grundkoerper + Sattelblock
        quader(context, id + "outer", vector(-ox / 2, -oy / 2, z0), vector(ox / 2, oy / 2, H));
        quader(context, id + "saddle", vector(-ox / 2, -oy / 2 - sag - 0.5 * millimeter, z0), vector(ox / 2, -oy / 2, H));
        opBoolean(context, id + "u1", { "tools" : neueKoerper(start), "operationType" : BooleanOperationType.UNION });
        var main = evaluateQuery(context, neueKoerper(start));
        var known = concatenateArrays([start, main]);

        // Innenraum, Sattelrundung, Kabelbinder-Kanaele, USB, Kabeldurchfuehrungen
        quader(context, id + "cavity", vector(-ix / 2, -iy / 2, w), vector(ix / 2, iy / 2, H + mm1));
        zyl(context, id + "tank", vector(z0, -oy / 2 - R, -mm1), vector(z0, -oy / 2 - R, H + mm1), R);
        quader(context, id + "tie1", vector(-ox / 2 - mm1, -oy / 2 - 7 * millimeter, 4 * millimeter),
            vector(ox / 2 + mm1, -oy / 2 - 4 * millimeter, 7 * millimeter));
        quader(context, id + "tie2", vector(-ox / 2 - mm1, -oy / 2 - 7 * millimeter, H - 7 * millimeter),
            vector(ox / 2 + mm1, -oy / 2 - 4 * millimeter, H - 4 * millimeter));
        quader(context, id + "usb", vector(-ox / 2 - mm1, -5 * millimeter, 7 * millimeter),
            vector(-ix / 2 + mm1, 5 * millimeter, 13 * millimeter));
        zyl(context, id + "cab1", vector(ix / 2 - mm1, -4.5 * millimeter, w + 9 * millimeter),
            vector(ox / 2 + mm1, -4.5 * millimeter, w + 9 * millimeter), 3.5 * millimeter);
        zyl(context, id + "cab2", vector(ix / 2 - mm1, 4.5 * millimeter, w + 9 * millimeter),
            vector(ox / 2 + mm1, 4.5 * millimeter, w + 9 * millimeter), 3.5 * millimeter);
        zyl(context, id + "cab3", vector(z0, iy / 2 - mm1, w + 9 * millimeter),
            vector(z0, oy / 2 + mm1, w + 9 * millimeter), 3 * millimeter);
        opBoolean(context, id + "c1", {
                    "targets" : qUnion(main),
                    "tools" : neueKoerper(known),
                    "operationType" : BooleanOperationType.SUBTRACTION
                });
        main = evaluateQuery(context, neueKoerper(start));
        known = concatenateArrays([start, main]);

        // Schraubdome + Auflagerippen fuer die Platine
        var n = 0;
        for (var sx in [-1, 1])
        {
            for (var sy in [-1, 1])
            {
                zyl(context, id + ("boss" ~ toString(n)), vector(sx * bx, sy * by, w), vector(sx * bx, sy * by, H), 3.5 * millimeter);
                n += 1;
            }
        }
        for (var sy in [-1, 1])
        {
            const yEdge = sy * definition.boardW / 2;
            quader(context, id + ("rib" ~ toString(n)), vector(-definition.boardL / 2, yEdge - 1.25 * millimeter, w),
                vector(definition.boardL / 2, yEdge + 1.25 * millimeter, w + 4 * millimeter));
            n += 1;
        }
        opBoolean(context, id + "u2", { "tools" : neueKoerper(start), "operationType" : BooleanOperationType.UNION });
        main = evaluateQuery(context, neueKoerper(start));
        known = concatenateArrays([start, main]);

        // Kernloecher M3 selbstschneidend
        for (var sx in [-1, 1])
        {
            for (var sy in [-1, 1])
            {
                zyl(context, id + ("hole" ~ toString(n)), vector(sx * bx, sy * by, H - 10 * millimeter),
                    vector(sx * bx, sy * by, H + mm1), 1.3 * millimeter);
                n += 1;
            }
        }
        opBoolean(context, id + "c2", {
                    "targets" : qUnion(main),
                    "tools" : neueKoerper(known),
                    "operationType" : BooleanOperationType.SUBTRACTION
                });
        main = evaluateQuery(context, neueKoerper(start));
        known = concatenateArrays([start, main]);

        // Deckel (zweiter Koerper, daneben in +Y)
        const lidY0 = oy / 2 + 8 * millimeter;
        const lidCy = lidY0 + oy / 2;
        quader(context, id + "lid", vector(-ox / 2, lidY0, z0), vector(ox / 2, lidY0 + oy, definition.lidT));
        const lid = evaluateQuery(context, neueKoerper(known));
        const known2 = concatenateArrays([known, lid]);
        for (var sx in [-1, 1])
        {
            for (var sy in [-1, 1])
            {
                zyl(context, id + ("lidhole" ~ toString(n)), vector(sx * bx, lidCy + sy * by, -mm1),
                    vector(sx * bx, lidCy + sy * by, definition.lidT + mm1), 1.7 * millimeter);
                n += 1;
            }
        }
        for (var k in [-2, -1, 0, 1, 2])
        {
            quader(context, id + ("vent" ~ toString(n)), vector(-12 * millimeter, lidCy + k * 3 * millimeter - 0.8 * millimeter, -mm1),
                vector(12 * millimeter, lidCy + k * 3 * millimeter + 0.8 * millimeter, definition.lidT + mm1));
            n += 1;
        }
        opBoolean(context, id + "c3", {
                    "targets" : qUnion(lid),
                    "tools" : neueKoerper(known2),
                    "operationType" : BooleanOperationType.SUBTRACTION
                });
    }, {
            boardL : 51.5 * millimeter,
            boardW : 28.3 * millimeter,
            clr : 1.2 * millimeter,
            wall : 2 * millimeter,
            depth : 18 * millimeter,
            bossSpace : 8 * millimeter,
            lidT : 2.5 * millimeter,
            tankR : 80 * millimeter
        });
