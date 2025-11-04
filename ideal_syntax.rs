type Props = {
    active: bool
    slot: NodeElement[]
}

fn CountButton(props: Props) -> NodeElement {
    let active = props.active;

    let count: i32 = ref(0);

    fn increment() {
        count += 1;
    }
    
    return(
        <button style=[active ? bg(blue.500) : bg(neutral.200), p(5), hover:bg(blue.600), active:bg(blue.700)] @click={increment}>
            if count > 0 {
                "ayo the count is {count}"
            }
            else {
                "click me"
            }
            {slot}

            for node in slot {
                "hello {node}"
            }
        </button>
    )
}