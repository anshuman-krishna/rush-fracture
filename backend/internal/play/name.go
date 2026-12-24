package play

import (
	"errors"
	"strings"
	"unicode"
	"unicode/utf8"

	"golang.org/x/text/cases"
	"golang.org/x/text/unicode/norm"
)

const (
	minName = 2
	maxName = 20
	// accents and vowel signs one letter may carry
	maxMarks = 3
	// punctuation a name may hold. it does not tell two names apart
	nameSigns = " _-.'"
)

var ErrBadName = errors.New("bad name")

// Name is a player's name as it is shown, and as it is compared: "Rook",
// "r_ook" and "R00k" are one name, so nobody can stand beside someone else on
// a board under what reads as the same thing.
//
// the letters must all come from one alphabet, which stops a latin name with
// a single cyrillic letter in it. a name written wholly in another alphabet
// can still look like a latin one; that is not caught.
type Name struct{ Text, Key string }

// what tells two names apart, once case is folded
var keyOf = strings.NewReplacer("0", "o", "1", "l", "i", "l", "\u0131", "l",
	" ", "", "_", "", "-", "", ".", "", "'", "")

func ParseName(raw string) (Name, error) {
	if len(raw) > maxName*utf8.UTFMax*(1+maxMarks) || !utf8.ValidString(raw) {
		return Name{}, ErrBadName
	}
	text := norm.NFC.String(strings.Join(strings.Fields(raw), " "))
	if n := utf8.RuneCountInString(text); n < minName || n > maxName {
		return Name{}, ErrBadName
	}
	var alphabet string
	marks, letters := 0, 0
	for _, r := range text {
		switch {
		case unicode.IsLetter(r):
			a := alphabetOf(r)
			if a == "" || (alphabet != "" && a != alphabet) {
				return Name{}, ErrBadName
			}
			alphabet, marks = a, 0
			letters++
		case unicode.IsMark(r):
			if marks++; marks > maxMarks || letters == 0 {
				return Name{}, ErrBadName
			}
		case r >= '0' && r <= '9':
			letters++
		case strings.ContainsRune(nameSigns, r):
		default:
			return Name{}, ErrBadName
		}
	}
	if letters < minName {
		return Name{}, ErrBadName
	}
	return Name{Text: text, Key: keyOf.Replace(cases.Fold().String(norm.NFKC.String(text)))}, nil
}

func alphabetOf(r rune) string {
	if r <= unicode.MaxLatin1 {
		return "Latin"
	}
	for name, table := range unicode.Scripts {
		if !unicode.Is(table, r) {
			continue
		}
		switch name {
		case "Common", "Inherited":
			return ""
		case "Han", "Hiragana", "Katakana", "Hangul", "Bopomofo":
			return "East Asian" // written together in one word
		}
		return name
	}
	return ""
}
