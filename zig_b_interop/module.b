add(x, y){
	return(x + y);
}

foo(){
	return(add(21, 21));
}

bar(){
	auto x, y;
	x = 23 + 23 + 23;
	y = &x;
	return(*y);
}
