#!/bin/sh
# # x-javascript -- JavaScript on x-lang
#
# ## tests/card-run.sh -- one program of docs/card.md, for the card check
#
# @author [Jon Ruttan](jonruttan@gmail.com)
# @copyright 2026 Jon Ruttan
# @license MIT No Attribution (MIT-0)
#
# Usage: card-run.sh FILE
#
# FILE run as a Script by X, the x under test; its standard input is this
# script's.
exec "${X:-x}" -l javascript -f "$1"
