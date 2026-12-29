if odin build src/words -build-mode:shared -out:out/words_tmp.so -debug -o:none; then
	mv out/words_tmp.so out/words.so
	echo "ok"
else
	echo "build failed"
fi
